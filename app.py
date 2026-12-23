import pandas as pd
import streamlit as st

st.set_page_config(page_title="Zippto Night Owl", layout="wide")

@st.cache_data
def load():
    d = pd.read_csv("clean_orders.csv.gz",compression="gzip", )
    st.write("Available columns:",d.columns.tolist())
    d["hour_band"] = pd.cut(d.hour, [-1, 3, 11, 17, 23],
                            labels=["00-04", "04-12", "12-18", "18-24"]).astype(str)
    return d

d = load()
st.title("Zippto Night Owl")

for col, label in [("city", "City"), ("hour_band", "Hour band (IST)"),
                   ("week", "Week"), ("experiment_group", "Experiment group")]:
    pick = st.sidebar.multiselect(label, sorted(d[col].unique()))
    if pick:
        d = d[d[col].isin(pick)]

if d.empty:
    st.warning("No orders for this filter.")
    st.stop()

def metrics(x):
    per_customer = x.groupby("customer_id").size()
    m = {"Orders": len(x), "GMV": x.gmv.sum(), "AOV": x.gmv.mean(),
         "On-time %": 100 * x.on_time.mean(), "Repeat %": 100 * (per_customer >= 2).mean()}
    if "contribution" in x:
        m["Margin/order"] = x.contribution.mean()
    return m

for box, (name, value) in zip(st.columns(6), metrics(d).items()):
    box.metric(name, f"{value:,.1f}" if isinstance(value, float) else f"{value:,}")

level = st.selectbox("Drill down by", ["city", "store_id", "hour_band", "hour", "week", "experiment_group"])
table = pd.DataFrame({k: metrics(g) for k, g in d.groupby(level)}).T
st.bar_chart(table[st.selectbox("Chart metric", table.columns)])
st.dataframe(table.round(2))

with st.expander("Order rows (first 1,000)"):
    st.dataframe(d.head(1000))
