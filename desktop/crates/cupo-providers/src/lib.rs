//! Cross-platform AI agent providers, schema-1 declarative engine, and secure OS integrations.

pub mod builtin;
pub mod declarative;
pub mod env;
pub mod money;
pub mod traits;

pub use builtin::LiveProviders;
pub use declarative::{
    DeclarativeDefinition, DeclarativeEvaluator, DeclarativeProvider, ShippedSpec,
};
pub use env::{
    Clock, FileAccess, HttpClient, HttpRequest, HttpResponse, KeyringSecretStore, OsFileAccess,
    OsProcessRunner, ProcessOutput, ProcessRunner, ProviderEnv, ReqwestHttpClient, SecretStore,
    SecretString, SystemClock,
};
pub use traits::{ProviderRegistry, TemplateDetector, UsageProvider};
