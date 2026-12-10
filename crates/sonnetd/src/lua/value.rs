use mlua::{Lua, Value as LValue};
use serde_json::Value;
pub(crate) fn to_lua(lua: &Lua, value: &Value) -> mlua::Result<LValue> {
    Ok(match value {
        Value::Null => LValue::NULL,
        Value::Bool(v) => LValue::Boolean(*v),
        Value::Number(n) => {
            if let Some(i) = n.as_i64() {
                LValue::Integer(i)
            } else {
                LValue::Number(
                    n.as_f64()
                        .ok_or_else(|| mlua::Error::runtime("invalid number"))?,
                )
            }
        }
        Value::String(s) => LValue::String(lua.create_string(s)?),
        Value::Array(values) => {
            let table = lua.create_table_with_capacity(values.len(), 0)?;
            for (i, v) in values.iter().enumerate() {
                table.raw_set(i + 1, to_lua(lua, v)?)?;
            }
            LValue::Table(table)
        }
        Value::Object(values) => {
            let table = lua.create_table_with_capacity(0, values.len())?;
            for (k, v) in values {
                table.raw_set(k.as_str(), to_lua(lua, v)?)?;
            }
            LValue::Table(table)
        }
    })
}
pub(crate) fn from_lua(value: LValue, depth: usize) -> mlua::Result<Value> {
    decode(value, depth, &mut 48_000, &mut Vec::new())
}
fn consume(remaining: &mut usize, amount: usize) -> mlua::Result<()> {
    *remaining = remaining
        .checked_sub(amount)
        .ok_or_else(|| mlua::Error::runtime("Lua result exceeds JSON size budget"))?;
    Ok(())
}
fn decode(
    value: LValue,
    depth: usize,
    remaining: &mut usize,
    ancestors: &mut Vec<*const std::ffi::c_void>,
) -> mlua::Result<Value> {
    consume(remaining, 8)?;
    if depth > 32 {
        return Err(mlua::Error::runtime(
            "JSON value exceeds nesting limit (cyclic table?)",
        ));
    }
    Ok(match value {
        LValue::Nil => Value::Null,
        LValue::LightUserData(v) if v.0.is_null() => Value::Null,
        LValue::Boolean(v) => Value::Bool(v),
        LValue::Integer(v) => Value::from(v),
        LValue::Number(v) => serde_json::Number::from_f64(v)
            .map(Value::Number)
            .ok_or_else(|| mlua::Error::runtime("non-finite JSON number"))?,
        LValue::String(v) => {
            let s = v.to_str()?;
            consume(remaining, s.len().saturating_mul(6))?;
            Value::String(s.to_owned())
        }
        LValue::Table(t) => {
            let pointer = t.to_pointer();
            if ancestors.contains(&pointer) {
                return Err(mlua::Error::runtime("cyclic JSON table"));
            }
            ancestors.push(pointer);
            let mut entries = Vec::new();
            for entry in t.clone().pairs::<LValue, LValue>() {
                if entries.len() == 4096 {
                    return Err(mlua::Error::runtime("table exceeds 4096 JSON entries"));
                }
                entries.push(entry?);
            }
            let n = t.raw_len();
            if n > 0
                && entries.len() == n
                && entries
                    .iter()
                    .all(|(k, _)| matches!(k,LValue::Integer(i) if *i>0 && *i<=n as i64))
            {
                let mut array = Vec::with_capacity(n);
                for i in 1..=n {
                    array.push(decode(t.raw_get(i)?, depth + 1, remaining, ancestors)?);
                }
                ancestors.pop();
                Value::Array(array)
            } else {
                let mut object = serde_json::Map::new();
                for (k, v) in entries {
                    let LValue::String(k) = k else {
                        return Err(mlua::Error::runtime(
                            "JSON object keys must be strings, arrays must be dense",
                        ));
                    };
                    let key = k.to_str()?;
                    consume(remaining, key.len().saturating_mul(6))?;
                    object.insert(key.to_owned(), decode(v, depth + 1, remaining, ancestors)?);
                }
                ancestors.pop();
                Value::Object(object)
            }
        }
        _ => return Err(mlua::Error::runtime("value cannot be represented as JSON")),
    })
}
