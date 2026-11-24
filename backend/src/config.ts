export interface Config {
  clientId: string;
  clientSecret: string;
  redirectUri: string;
  /** base64, 32 bytes */
  encKey: string;
  appCallbackUrl: string;
  databaseUrl: string;
}

export function loadConfig(env: Record<string, string | undefined> = process.env): Config {
  const need = (name: string) => {
    const value = env[name];
    if (!value) throw new Error(`Missing env ${name}`);
    return value;
  };
  return {
    clientId: need('WHOOP_CLIENT_ID'),
    clientSecret: need('WHOOP_CLIENT_SECRET'),
    redirectUri: need('WHOOP_REDIRECT_URI'),
    encKey: need('TOKEN_ENC_KEY'),
    appCallbackUrl: env.APP_CALLBACK_URL || 'trackerrings://whoop',
    databaseUrl: need('DATABASE_URL'),
  };
}
