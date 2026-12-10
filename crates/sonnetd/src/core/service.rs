use crate::Result;
/// Lifecycle boundary for event-driven background services.
pub trait Service {
    fn start(&mut self) -> Result<()>;
    fn stop(&mut self);
}
