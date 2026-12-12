export const APP_ROLE = "comunidad_deportiva_app";

export function validateEnvironment(env: Record<string, unknown>) {
  const mode = env.NODE_ENV ?? "development";
  if (mode !== "development" && mode !== "test" && mode !== "production") {
    throw new Error("NODE_ENV debe ser development, test o production");
  }

  const port = Number(env.PORT ?? 3000);
  if (!Number.isInteger(port) || port < 1 || port > 65535) {
    throw new Error("PORT debe ser un puerto TCP válido");
  }
  const host = env.HOST ?? "127.0.0.1";
  if (typeof host !== "string" || !/^[a-zA-Z0-9.:-]+$/.test(host)) {
    throw new Error("HOST inválido");
  }

  const origins = String(env.CORS_ORIGINS ?? "")
    .split(",")
    .map((item) => item.trim())
    .filter(Boolean);
  for (const origin of origins) {
    try {
      const url = new URL(origin);
      if (
        !["http:", "https:"].includes(url.protocol) ||
        url.origin !== origin ||
        (mode === "production" && url.protocol !== "https:")
      ) {
        throw new Error();
      }
    } catch {
      throw new Error(
        "CORS_ORIGINS requiere orígenes HTTP(S) exactos y HTTPS en producción",
      );
    }
  }

  const runtimeUrl = env.DATABASE_RUNTIME_URL;
  try {
    if (typeof runtimeUrl !== "string") throw new Error();
    const url = new URL(runtimeUrl);
    if (
      !["postgres:", "postgresql:"].includes(url.protocol) ||
      !url.hostname ||
      !url.password ||
      decodeURIComponent(url.username) !== APP_ROLE ||
      url.search ||
      url.hash ||
      url.pathname !== "/salepichanga_db"
    ) {
      throw new Error();
    }
  } catch {
    throw new Error(
      "DATABASE_RUNTIME_URL debe identificar exclusivamente el rol aplicativo y salepichanga_db",
    );
  }

  const authUrl = env.DATABASE_AUTH_URL;
  const csrfKey = env.AUTH_CSRF_KEY;
  const authOrigin = env.AUTH_ORIGIN;
  if (authUrl || csrfKey || authOrigin) {
    try {
      if (
        typeof authUrl !== "string" ||
        typeof csrfKey !== "string" ||
        typeof authOrigin !== "string" ||
        !/^[a-f0-9]{64}$/i.test(csrfKey)
      )
        throw new Error();
      const database = new URL(authUrl);
      const origin = new URL(authOrigin);
      if (
        !["postgres:", "postgresql:"].includes(database.protocol) ||
        !database.hostname ||
        !database.password ||
        decodeURIComponent(database.username) !== "salepichanga_auth_gateway" ||
        database.pathname !== "/salepichanga_db" ||
        database.search ||
        database.hash ||
        origin.origin !== authOrigin ||
        !["https:", "http:"].includes(origin.protocol) ||
        (origin.protocol === "http:" &&
          (mode === "production" ||
            !["127.0.0.1", "[::1]", "localhost"].includes(origin.hostname)))
      ) {
        throw new Error();
      }
    } catch {
      throw new Error(
        "Configuración Y02 inválida. Verificar rol dedicado, origen y clave CSRF",
      );
    }
  }

  return {
    DATABASE_AUTH_URL: authUrl || undefined,
    AUTH_CSRF_KEY: csrfKey || undefined,
    AUTH_ORIGIN: authOrigin || undefined,
    AUTH_COOKIE_SECURE:
      mode === "production" ||
      (typeof authOrigin === "string" && authOrigin.startsWith("https:")),
    NODE_ENV: mode,
    HOST: host,
    PORT: port,
    CORS_ORIGINS: [...new Set(origins)],
    DATABASE_RUNTIME_URL: runtimeUrl,
  };
}
