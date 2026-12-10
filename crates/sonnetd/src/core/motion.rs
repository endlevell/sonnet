use crate::{Error, Result, config::SettingsStore};
use serde_json::{Map, Value};
use std::rc::Rc;

/// Preserves the motion IPC API while storing overrides with shell preferences.
pub struct MotionService(Rc<SettingsStore>);

impl MotionService {
    pub fn new(settings: Rc<SettingsStore>) -> Self {
        Self(settings)
    }

    pub fn get(&self) -> Value {
        Value::Object(self.0.values("motion."))
    }

    pub fn set(&self, patch: &Value) -> Result<Value> {
        let patch = patch.as_object().ok_or_else(|| {
            Error::InvalidArgs("motion.set expects an object of motion overrides".into())
        })?;
        let patch = patch
            .iter()
            .map(|(name, value)| (format!("motion.{name}"), value.clone()))
            .collect::<Map<_, _>>();
        self.0.set(&Value::Object(patch), false)?;
        Ok(self.get())
    }

    pub fn reset(&self) -> Value {
        self.0.reset("motion.");
        self.get()
    }

    pub(crate) fn settings(&self) -> Value {
        self.0.snapshot()
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    #[test]
    fn patches_are_atomic_and_events_only_report_changes() {
        let bus = Rc::new(crate::core::EventBus::new());
        let motion = MotionService::new(Rc::new(SettingsStore::new(
            "unused.json".into(),
            bus.clone(),
        )));
        let mut events = bus.subscribe();
        let patch = json!({"widthSpring":3.8,"heightDamping":0.32});
        assert_eq!(motion.set(&patch).unwrap(), patch);
        assert_eq!(events.try_recv().unwrap().wire().event, "settings.changed");
        assert_eq!(events.try_recv().unwrap().wire().event, "motion.changed");
        assert!(motion.set(&json!({"widthSpring":4.1,"epsilon":0})).is_err());
        assert!(motion.set(&json!({"other":1})).is_err());
        assert_eq!(motion.get(), patch);
        assert_eq!(motion.set(&patch).unwrap(), patch);
        assert!(events.try_recv().is_err());
        assert_eq!(
            motion.set(&json!({"widthSpring":null})).unwrap(),
            json!({"heightDamping":0.32})
        );
        assert_eq!(motion.reset(), json!({}));
    }

    #[test]
    fn launcher_timing_accepts_whole_milliseconds_and_keeps_the_stagger_bounded() {
        let motion = MotionService::new(Rc::new(SettingsStore::new(
            "unused.json".into(),
            Rc::new(crate::core::EventBus::new()),
        )));
        let patch = json!({"launcherRowStagger":15.0,"launcherRowEnterDuration":120.0,"launcherSelectedScale":1.05});
        assert_eq!(motion.set(&patch).unwrap(), patch);
        assert!(motion.set(&json!({"launcherRowStagger":16})).is_err());
        assert!(motion.set(&json!({"launcherPressDuration":55.5})).is_err());
        assert_eq!(motion.get(), patch);
    }
}
