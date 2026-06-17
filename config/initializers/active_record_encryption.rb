# ActiveRecord encryption is used to store third-party OAuth tokens
# (provider_connections.access_token / refresh_token) encrypted at rest.
#
# Keys come from the environment when provided — recommended for production and
# required if you ever want to rotate keys independently of SECRET_KEY_BASE.
# Otherwise they are derived deterministically from SECRET_KEY_BASE so a
# self-hoster gets encryption with zero extra setup. (Rotating SECRET_KEY_BASE
# then makes stored tokens undecryptable; users simply reconnect their accounts.)
derive = lambda do |label|
  secret = ENV["SECRET_KEY_BASE"].presence || Rails.application.secret_key_base
  ActiveSupport::KeyGenerator
    .new(secret, hash_digest_class: OpenSSL::Digest::SHA256)
    .generate_key("active-record-encryption-#{label}", 32)
    .unpack1("H*")
end

ActiveRecord::Encryption.configure(
  primary_key: ENV["AR_ENCRYPTION_PRIMARY_KEY"].presence || derive.call("primary-key"),
  deterministic_key: ENV["AR_ENCRYPTION_DETERMINISTIC_KEY"].presence || derive.call("deterministic-key"),
  key_derivation_salt: ENV["AR_ENCRYPTION_KEY_DERIVATION_SALT"].presence || derive.call("key-derivation-salt")
)
