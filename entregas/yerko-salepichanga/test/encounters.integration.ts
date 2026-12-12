import { INestApplication } from "@nestjs/common";
import { Test } from "@nestjs/testing";
import { PrismaPg } from "@prisma/adapter-pg";
import { randomUUID } from "node:crypto";
import { Pool } from "pg";
import request from "supertest";
import { AppModule } from "../src/app.module";
import { configureHttp } from "../src/common/http";
import { PrismaClient } from "../src/database/generated/client";

const y03 = process.env.Y03_ISOLATED === "1" ? describe : describe.skip;
const activity = "20000000-0000-4000-8000-000000000001";
const municipality = "20000000-0000-4000-8000-000000000002";
const place = "20000000-0000-4000-8000-000000000003";
const origin = "http://127.0.0.1:4000";
const api = "/api/v1";
const future = (hours: number) =>
  new Date(Date.now() + hours * 3600000).toISOString();

y03("Y03 autenticado en PostgreSQL aislado", () => {
  let app: INestApplication;
  let a: ReturnType<typeof request.agent>;
  let b: ReturnType<typeof request.agent>;
  let gateway: PrismaClient;
  let publicPool: Pool;
  let tokenA: string;
  let tokenB: string;

  function extract(headers: string[] | string, name: string) {
    const value = (typeof headers === "string" ? [headers] : headers).find(
      (line) => line.startsWith(name + "="),
    );
    if (!value) throw new Error("Cookie de prueba ausente");
    return value.split(";")[0].slice(name.length + 1);
  }
  async function write(
    agent: ReturnType<typeof request.agent>,
    path: string,
    body: object = {},
    method: "post" | "patch" = "post",
  ) {
    const xsrf = await agent.get(api + "/auth/csrf").expect(200);
    return agent[method](api + path)
      .set("origin", origin)
      .set("X-XSRF-TOKEN", extract(xsrf.headers["set-cookie"], "XSRF-TOKEN"))
      .send(body);
  }
  async function account(agent: ReturnType<typeof request.agent>) {
    const email = "y03-" + randomUUID() + "@example.invalid";
    const password = "y03-isolated-fixture";
    expect(
      (
        await write(agent, "/auth/registro", {
          email,
          password,
          nombres: "Prueba",
          apellidos: "Y03",
          nombre_publico: "Organiza",
        })
      ).status,
    ).toBe(201);
    const login = await write(agent, "/auth/login", { email, password });
    expect(login.status).toBe(200);
    return extract(login.headers["set-cookie"], "sp_session");
  }
  const draft = () => ({
    actividad_id: activity,
    lugar_id: place,
    titulo: "Prueba Y03",
    instrucciones_privadas: "privado",
    descripcion: "nota",
    inicio_en: future(24),
    termino_en: future(26),
    max_participantes: 10,
    vacantes_ofertadas: 2,
    aporte_clp: 1000,
  });

  beforeAll(async () => {
    const module = await Test.createTestingModule({
      imports: [AppModule],
    }).compile();
    app = module.createNestApplication({ logger: false });
    configureHttp(app);
    await app.init();
    a = request.agent(app.getHttpServer());
    b = request.agent(app.getHttpServer());
    tokenA = await account(a);
    tokenB = await account(b);
    gateway = new PrismaClient({
      adapter: new PrismaPg({
        connectionString: process.env.DATABASE_AUTH_URL,
        max: 1,
      }),
    });
    publicPool = new Pool({
      connectionString: process.env.DATABASE_RUNTIME_URL,
    });
  });
  afterAll(async () => {
    await gateway?.$disconnect();
    await publicPool?.end();
    await app?.close();
  });

  it("sirve catálogos activos, filtros y DTO públicos sin dirección privada", async () => {
    const activities = await a.get(api + "/catalogos/actividades").expect(200);
    expect(activities.body).toEqual(
      expect.arrayContaining([expect.objectContaining({ id: activity })]),
    );
    await a.get(api + "/catalogos/comunas").expect(200);
    await a
      .get(api + "/catalogos/lugares")
      .query({ comuna: municipality })
      .expect(200, [
        { id: place, comuna_id: municipality, nombre: "Cancha Y03" },
      ]);
    await a
      .get(api + "/catalogos/lugares")
      .query({ comuna: "no-es-un-uuid" })
      .expect(400);
  });

  it("crea, edita, publica de forma idempotente, comparte, duplica, cierra y cancela", async () => {
    expect(
      (
        await write(a, "/encuentros", {
          ...draft(),
          organizador_id: randomUUID(),
        })
      ).status,
    ).toBe(400);
    expect(
      (await write(a, "/encuentros", { ...draft(), inicio_en: future(-2) }))
        .status,
    ).toBe(400);
    const created = await write(a, "/encuentros", draft());
    expect(created.status).toBe(201);
    const id = created.body.id;
    await a.get(api + "/encuentros/" + id).expect(404);
    await b.get(api + "/encuentros/mis").expect(200, []);
    expect(
      (await write(b, "/encuentros/" + id, { titulo: "otro" }, "patch")).status,
    ).toBe(403);
    expect(
      (
        await write(
          a,
          "/encuentros/" + id,
          { titulo: "Publicado Y03" },
          "patch",
        )
      ).status,
    ).toBe(200);
    const csrf = await a.get(api + "/auth/csrf").expect(200);
    const challenge = extract(csrf.headers["set-cookie"], "XSRF-TOKEN");
    const publish = () =>
      a
        .post(api + "/encuentros/" + id + "/publicar")
        .set("origin", origin)
        .set("X-XSRF-TOKEN", challenge);
    const publications = await Promise.all([publish(), publish()]);
    expect(publications.map((result) => result.status)).toEqual([200, 200]);
    expect(publications[0].body.publicado_en).toBe(
      publications[1].body.publicado_en,
    );
    expect(
      (await write(a, "/encuentros/" + id, { inicio_en: future(30) }, "patch"))
        .status,
    ).toBe(409);
    const invitation = await write(a, "/encuentros/" + id + "/invitacion");
    expect(invitation.body).toEqual({ ruta: "/encuentros/" + id });
    const card = await request(app.getHttpServer())
      .get(api + invitation.body.ruta)
      .expect(200);
    expect(card.body).toMatchObject({
      id,
      cupos: 2,
      convocatoria: "ABIERTA",
      aporte_clp: 1000,
    });
    expect(card.body).not.toHaveProperty("instrucciones_privadas");
    expect(card.body).not.toHaveProperty("organizador_id");
    const listed = await a
      .get(api + "/encuentros")
      .query({
        comuna: municipality,
        actividad: activity,
        desde: future(20),
        hasta: future(25),
      })
      .expect(200);
    expect(listed.body).toEqual(expect.arrayContaining([card.body]));
    const copied = await write(a, "/encuentros/" + id + "/duplicar", {
      inicio_en: future(48),
      termino_en: future(50),
    });
    expect(copied.status).toBe(201);
    expect(copied.body).toMatchObject({
      estado: "BORRADOR",
      instrucciones_privadas: null,
      publicado_en: null,
    });
    expect(copied.body.id).not.toBe(id);
    expect((await write(a, "/encuentros/" + id + "/finalizar")).status).toBe(
      409,
    );
    expect((await write(a, "/encuentros/" + id + "/cerrar")).status).toBe(200);
    const afterClosing = await a.get(api + "/encuentros").expect(200);
    expect(afterClosing.body).not.toEqual(
      expect.arrayContaining([expect.objectContaining({ id })]),
    );
    const closed = await a.get(api + "/encuentros/" + id).expect(200);
    expect(closed.body.convocatoria).toBe("CERRADA");
    expect(
      (
        await write(a, "/encuentros/" + id + "/cancelar", {
          motivo: "Suspendido",
        })
      ).status,
    ).toBe(200);
    expect(
      (await a.get(api + "/encuentros/" + id).expect(200)).body.estado,
    ).toBe("CANCELADO");
  });

  it("limita SQL a wrappers y no mezcla identidad tras commit o rollback en el mismo PID", async () => {
    await expect(
      publicPool.query("SELECT * FROM sp_enc.command(NULL,'crear',NULL,'{}')"),
    ).rejects.toMatchObject({ code: "42501" });
    const first = await gateway.$queryRaw<{ pid: number; actor: string }[]>`
    SELECT pg_backend_pid() AS pid,item->>'organizador_id' AS actor
    FROM sp_enc.command(${tokenA}::text,'crear',NULL,${JSON.stringify(draft())}::jsonb) item
  `;
    const abort = new Error("y03 rollback");
    await expect(
      gateway.$transaction(async (tx) => {
        const result = await tx.$queryRaw<{ pid: number; actor: string }[]>`
      SELECT pg_backend_pid() AS pid,item->>'organizador_id' AS actor
      FROM sp_enc.command(${tokenB}::text,'crear',NULL,${JSON.stringify({ ...draft(), titulo: "Rollback Y03" })}::jsonb) item
    `;
        expect(result[0].pid).toBe(first[0].pid);
        expect(result[0].actor).not.toBe(first[0].actor);
        throw abort;
      }),
    ).rejects.toBe(abort);
    const mine = await b.get(api + "/encuentros/mis").expect(200);
    expect(mine.body).toEqual([]);
  });
});
