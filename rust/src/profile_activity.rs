//! 读取资料活动数据；不触发支付、兑换或抽奖。
use crate::{
    engine::Engine,
    network::{CoreError, Result},
};
use reqwest::Method;
use serde_json::{Value, json};

impl Engine {
    pub async fn profile_activity(&self, kind: &str) -> Result<Value> {
        let token = &self.token;
        match kind {
            "getMembership" => {
                let (plans, benefits) = tokio::try_join!(
                    self.net
                        .json("v1/vip/vip-product-list", token, json!({"platform": "Web"})),
                    self.net.json_with_method(
                        "v1/vip/vip-benefits-list",
                        token,
                        Method::GET,
                        Value::Null
                    ),
                )?;
                Ok(json!({
                    "plans": items(&plans, &["name", "description", "price"]),
                    "benefits": items(&benefits, &["name", "description"]),
                }))
            }
            "getCoinStore" => {
                let data = self
                    .net
                    .json(
                        "v1/coin/shop/product-recommend",
                        token,
                        json!({"page": 1, "size": 100}),
                    )
                    .await?;
                Ok(
                    json!({"products": items(&data, &["name", "description", "price", "priceVip", "stock"])}),
                )
            }
            "getCoinTasks" => {
                let data = self
                    .net
                    .json("v1/coin/task/my-task-info", token, json!({}))
                    .await?;
                let keys = [
                    "avatarEditNumber",
                    "nicknameEditNumber",
                    "adsWatchNumber",
                    "raffleTimes",
                ];
                if keys.iter().all(|key| data[*key].as_u64().is_none()) {
                    return Err(CoreError::new("protocol", "无法读取金币任务"));
                }
                Ok(project(&data, &keys))
            }
            _ => unreachable!(),
        }
    }
}

fn items(data: &Value, keys: &[&str]) -> Vec<Value> {
    data["list"]
        .as_array()
        .into_iter()
        .flatten()
        .filter(|item| item["name"].as_str().is_some_and(|name| !name.is_empty()))
        .map(|item| project(item, keys))
        .collect()
}

fn project(value: &Value, keys: &[&str]) -> Value {
    Value::Object(
        keys.iter()
            .filter_map(|key| {
                value
                    .get(key)
                    .map(|field| ((*key).to_owned(), field.clone()))
            })
            .collect(),
    )
}
