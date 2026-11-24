CREATE TABLE IF NOT EXISTS installs (
  id           uuid PRIMARY KEY,
  secret_hash  text NOT NULL,
  created_at   timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS oauth_states (
  state       text PRIMARY KEY,
  install_id  uuid NOT NULL REFERENCES installs(id) ON DELETE CASCADE,
  expires_at  timestamptz NOT NULL
);

CREATE TABLE IF NOT EXISTS whoop_tokens (
  install_id     uuid PRIMARY KEY REFERENCES installs(id) ON DELETE CASCADE,
  access_enc     text NOT NULL,
  refresh_enc    text NOT NULL,
  expires_at     timestamptz NOT NULL,
  scope          text NOT NULL DEFAULT '',
  whoop_user_id  bigint,
  connected_at   timestamptz NOT NULL,
  lease_until    timestamptz,
  updated_at     timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS whoop_cache (
  install_id  uuid NOT NULL REFERENCES installs(id) ON DELETE CASCADE,
  key         text NOT NULL,
  payload     jsonb NOT NULL,
  fetched_at  timestamptz NOT NULL,
  PRIMARY KEY (install_id, key)
);
