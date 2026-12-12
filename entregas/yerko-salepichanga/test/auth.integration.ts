import { INestApplication } from "@nestjs/common";
import { Test } from "@nestjs/testing";
import { PrismaPg } from "@prisma/adapter-pg";
import { createHash, randomUUID } from "node:crypto";
import { Pool } from "pg";
import request from "supertest";
import { AppModule } from "../src/app.module";
import { configureHttp } from "../src/common/http";
import { PrismaClient } from "../src/database/generated/client";

const origin = "http://127.0.0.1:4000";
const fixturePassword = "isolated-password-fixture";

// Explicit opt-in. The harness verifies the instance and tag before setting this marker.
const onlyIsolated =
  process.env.Y02_ISOLATED === "1" ? describe : describe.skip;
onlyIsolated("Y02 HTTP y PostgreSQL aislado", () => {
  let app: INestApplication;
  let client: PrismaClient;
  let acl: Pool;
  let alpha: ReturnType<typeof request.agent>;
  let bravo: ReturnType<typeof request.agent>;
  const aEmail = "y02-a-" + randomUUID() + "@example.org";
  const bEmail = "y02-b-" + randomUUID() + "@example.org";
  const fields = (email: string) => ({
    nombres: "Prueba",
    apellidos: "Y02",
    nombre_publico: "Perfil Y02",
    email,
    password: fixturePassword,
  });

  async function csrf(agent: ReturnType<typeof request.agent>) {
    const response = await agent.get("/api/v1/auth/csrf").expect(200);
    return cookieValue(response.headers["set-cookie"], "XSRF-TOKEN");
  }

  function cookieValue(headers: string[] | string, name: string) {
    const lines = typeof headers === "string" ? [headers] : headers;
    const line = lines.find((value) => value.startsWith(name + "="));
    if (!line) throw new Error("Cookie de prueba ausente");
    return line.split(";")[0].slice(name.length + 1);
  }

  function write(
    agent: ReturnType<typeof request.agent>,
    route: string,
    token: string,
    body: object = {},
    method: "post" | "patch" = "post",
  ) {
    return agent[method]("/api/v1/" + route)
      .set("origin", origin)
      .set("X-XSRF-TOKEN", token)
      .send(body);
  }

  beforeAll(async () => {
    const module = await Test.createTestingModule({
      imports: [AppModule],
    }).compile();
    app = module.createNestApplication({ logger: false });
    configureHttp(app);
    await app.init();
    const url = process.env.DATABASE_AUTH_URL;
    if (!url) throw new Error("Falta conexión aislada");
    client = new PrismaClient({
      adapter: new PrismaPg({ connectionString: url, max: 1 }),
    });
    acl = new Pool({ connectionString: url, max: 1 });
    alpha = request.agent(app.getHttpServer());
    bravo = request.agent(app.getHttpServer());
  });

  afterAll(async () => {
    await acl?.end();
    await client?.$disconnect();
    await app?.close();
  });

  it("registra usuarios y rechaza duplicados concurrentes, entradas inválidas y campos internos", async () => {
    const nonce = await csrf(alpha);
    await write(alpha, "auth/registro", nonce, {
      ...fields(aEmail),
      rol: "ADMIN",
    }).expect(400);
    await write(alpha, "auth/registro", nonce, {
      ...fields(aEmail),
      email: "bad",
    }).expect(400);
    await write(alpha, "auth/registro", nonce, {
      ...fields(aEmail),
      password: "short",
    }).expect(400);
    await write(alpha, "auth/registro", nonce, {}).expect(400);
    const results = await Promise.all([
      write(alpha, "auth/registro", nonce, fields(aEmail)),
      write(alpha, "auth/registro", nonce, fields(aEmail)),
    ]);
    expect(results.map((r) => r.status).sort()).toEqual([201, 409]);
    expect(results.find((r) => r.status === 201)?.body).toEqual({
      status: "registered",
    });
    await write(
      bravo,
      "auth/registro",
      await csrf(bravo),
      fields(bEmail),
    ).expect(201);
  });

  it("autentica y rota cookies con respuestas genéricas y controles CSRF reales", async () => {
    const nonce = await csrf(alpha);
    await alpha
      .post("/api/v1/auth/login")
      .set("origin", origin)
      .send(fields(aEmail))
      .expect(403);
    await write(alpha, "auth/login", nonce, {
      email: aEmail,
      password: fixturePassword,
    })
      .set("origin", "https://other.example")
      .expect(403);
    await write(alpha, "auth/login", nonce.slice(0, -1) + "z", {
      email: aEmail,
      password: fixturePassword,
    }).expect(403);
    await write(alpha, "auth/login", nonce, {
      email: aEmail,
      password: fixturePassword,
      returnTo: "//other.example",
    }).expect(400);
    const wrong = await write(alpha, "auth/login", nonce, {
      email: aEmail,
      password: "incorrect",
    }).expect(401);
    const absent = await write(alpha, "auth/login", nonce, {
      email: "absent@example.org",
      password: "incorrect",
    }).expect(401);
    expect(absent.body.code).toBe(wrong.body.code);
    const result = await write(alpha, "auth/login", nonce, {
      email: aEmail,
      password: fixturePassword,
    }).expect(200);
    expect(result.headers["set-cookie"][0]).toMatch(
      /Path=\/api\/v1;.*HttpOnly; SameSite=Lax/i,
    );
    expect(result.headers["x-content-type-options"]).toBe("nosniff");
    expect(result.body).toEqual({ status: "ok" });
    await write(
      alpha,
      "usuarios/me",
      nonce,
      { nombre_publico: "fail" },
      "patch",
    ).expect(403);
    await write(bravo, "auth/login", await csrf(bravo), {
      email: bEmail,
      password: fixturePassword,
    }).expect(200);
    const prior = cookieValue(result.headers["set-cookie"], "sp_session");
    const rotation = await write(alpha, "auth/login", await csrf(alpha), {
      email: aEmail,
      password: fixturePassword,
    }).expect(200);
    expect(cookieValue(rotation.headers["set-cookie"], "sp_session")).not.toBe(
      prior,
    );
    await request(app.getHttpServer())
      .get("/api/v1/usuarios/me")
      .set("cookie", "sp_session=" + prior)
      .expect(401);
  });

  it("atribuye el perfil a su sesión y permite consultar únicamente el nombre público", async () => {
    const a = (await alpha.get("/api/v1/usuarios/me").expect(200)).body;
    const b = (await bravo.get("/api/v1/usuarios/me").expect(200)).body;
    expect(a.id).not.toBe(b.id);
    expect(a).toEqual(
      expect.objectContaining({
        email: aEmail,
        rol: "USUARIO",
        email_verificado: false,
      }),
    );
    expect(a).not.toHaveProperty("password_hash");
    await request(app.getHttpServer())
      .get("/api/v1/usuarios/me")
      .set("x-actor-id", a.id)
      .expect(401);
    const n1 = await csrf(alpha);
    const n2 = await csrf(bravo);
    await write(
      alpha,
      "usuarios/me",
      n2,
      { nombre_publico: "Fail" },
      "patch",
    ).expect(403);
    await write(
      alpha,
      "usuarios/me",
      n1,
      { id: b.id, rol: "ADMIN" },
      "patch",
    ).expect(400);
    const updates = await Promise.all([
      write(
        alpha,
        "usuarios/me",
        n1,
        { nombre_publico: "Alpha Y02" },
        "patch",
      ).expect(200),
      write(
        bravo,
        "usuarios/me",
        n2,
        { nombre_publico: "Bravo Y02" },
        "patch",
      ).expect(200),
    ]);
    expect(updates.map((r) => r.body.id)).toEqual([a.id, b.id]);
    await alpha
      .get("/api/v1/usuarios/" + b.id + "/nombre-publico")
      .expect(200, { nombre_publico: "Bravo Y02" });
  });

  it("reutiliza la conexión física Prisma sin trasladar identidad tras error, rollback y commit", async () => {
    const tokenA = await write(alpha, "auth/login", await csrf(alpha), {
      email: aEmail,
      password: fixturePassword,
    }).expect(200);
    const tokenB = await write(bravo, "auth/login", await csrf(bravo), {
      email: bEmail,
      password: fixturePassword,
    }).expect(200);
    const a = cookieValue(tokenA.headers["set-cookie"], "sp_session");
    const b = cookieValue(tokenB.headers["set-cookie"], "sp_session");

    const [initial] = await client.$queryRaw<{ pid: number; id: string }[]>`
      SELECT pg_backend_pid() AS pid, id FROM sp_auth.profile(${a}::text)
    `;
    await expect(
      client.$transaction(async (tx) => {
        const [profile] = await tx.$queryRaw<{ id: string }[]>`
        SELECT id FROM sp_auth.update_profile(${a}::text,null,null,'Rollback Y02',null,false)
      `;
        expect(profile.id).toBe(initial.id);
        throw new Error("rollback fixture");
      }),
    ).rejects.toThrow("rollback fixture");

    const [following] = await client.$transaction(
      (tx) => tx.$queryRaw<{ pid: number; id: string }[]>`
      SELECT pg_backend_pid() AS pid, id FROM sp_auth.profile(${b}::text)
    `,
    );
    expect(following.pid).toBe(initial.pid);
    expect(following.id).not.toBe(initial.id);
    await expect(
      client.$queryRaw`SELECT * FROM sp_auth.profile(${initial.id}::text)`,
    ).resolves.toEqual([]);
    const fingerprint = createHash("sha256").update(a).digest("hex");
    await expect(
      client.$queryRaw`SELECT * FROM sp_auth.profile(${fingerprint}::text)`,
    ).resolves.toEqual([]);
    await alpha
      .get("/api/v1/usuarios/me")
      .expect(200)
      .expect(({ body }: { body: { nombre_publico: string } }) => {
        expect(body.nombre_publico).toBe("Alpha Y02");
      });
  });

  it("comprueba privilegios efectivos, revoca la sesión y protege auditoría", async () => {
    const {
      rows: [row],
    } = await acl.query(`
      SELECT current_user AS role,
      has_schema_privilege('comunidad_deportiva_app','sp_auth','USAGE') AS app_auth,
      pg_has_role('salepichanga_auth_executor','MEMBER') AS executor_member,
      has_function_privilege('sp_auth.lock_session(text)','EXECUTE') AS internal_execute
    `);
    expect(row).toEqual({
      role: "salepichanga_auth_gateway",
      app_auth: false,
      executor_member: false,
      internal_execute: false,
    });
    await expect(
      acl.query("SELECT 1 FROM public.usuarios LIMIT 0"),
    ).rejects.toMatchObject({ code: "42501" });
    await expect(
      acl.query("SELECT 1 FROM public.sesiones LIMIT 0"),
    ).rejects.toMatchObject({ code: "42501" });
    await expect(
      acl.query("SELECT 1 FROM public.auditoria LIMIT 0"),
    ).rejects.toMatchObject({ code: "42501" });
    const auth = await write(alpha, "auth/login", await csrf(alpha), {
      email: aEmail,
      password: fixturePassword,
    }).expect(200);
    const token = cookieValue(auth.headers["set-cookie"], "sp_session");
    await alpha.post("/api/v1/auth/logout").set("origin", origin).expect(403);
    const logout = await write(alpha, "auth/logout", await csrf(alpha)).expect(
      204,
    );
    expect(logout.headers["set-cookie"][0]).toMatch(
      /^sp_session=; Path=\/api\/v1/,
    );
    await request(app.getHttpServer())
      .get("/api/v1/usuarios/me")
      .set("cookie", "sp_session=" + token)
      .expect(401);
  });

  it("limita solicitudes de login sin confiar en X-Forwarded-For", async () => {
    const statuses = [];
    for (let i = 0; i < 21; i++) {
      const response = await bravo
        .post("/api/v1/auth/login")
        .set("x-forwarded-for", "192.0.2." + (i + 1))
        .send({});
      statuses.push(response.status);
    }
    expect(statuses).toContain(429);
  });
});
