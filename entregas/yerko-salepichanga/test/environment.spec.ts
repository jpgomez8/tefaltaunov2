import { validateEnvironment } from "../src/config/environment";

const valid = {
  NODE_ENV: "test",
  DATABASE_RUNTIME_URL:
    "postgresql://comunidad_deportiva_app:fixture@127.0.0.1:5436/salepichanga_db",
};

describe("environment", () => {
  it("defaults to loopback with no allowed browser origins", () => {
    expect(validateEnvironment(valid)).toMatchObject({
      HOST: "127.0.0.1",
      PORT: 3000,
      CORS_ORIGINS: [],
    });
  });

  it.each(["*", "https://example.com/path", "https://example.com/"])(
    "rejects CORS origin %s",
    (origin) => {
      expect(() =>
        validateEnvironment({ ...valid, CORS_ORIGINS: origin }),
      ).toThrow("CORS_ORIGINS");
    },
  );

  it("rejects administrator, malformed URL and connection overrides", () => {
    for (const url of [
      valid.DATABASE_RUNTIME_URL.replace("comunidad_deportiva_app", "postgres"),
      "malformed",
      valid.DATABASE_RUNTIME_URL + "?user=postgres",
    ]) {
      expect(() =>
        validateEnvironment({ ...valid, DATABASE_RUNTIME_URL: url }),
      ).toThrow("DATABASE_RUNTIME_URL");
    }
  });

  it("validates production origins and TCP port", () => {
    expect(() =>
      validateEnvironment({
        ...valid,
        NODE_ENV: "production",
        CORS_ORIGINS: "http://example.com",
      }),
    ).toThrow("CORS_ORIGINS");
    expect(() => validateEnvironment({ ...valid, PORT: "65536" })).toThrow(
      "PORT",
    );
  });
});
