import { INestApplication } from "@nestjs/common";
import { Test } from "@nestjs/testing";
import { randomUUID } from "node:crypto";
import { Pool } from "pg";
import request from "supertest";
import { AppModule } from "../src/app.module";
import { configureHttp } from "../src/common/http";

const isolated = process.env.JP01_ISOLATED === "1" ? describe : describe.skip;
const api = "/api/v1";
const origin = "http://127.0.0.1:4000";
type Agent = ReturnType<typeof request.agent>;
type Account = { agent: Agent; id: string; token: string };

function cookie(headers: string[] | string, name: string) {
  const line = [headers].flat().find((v) => v.startsWith(name + "="));
  if (!line) throw new Error("Cookie de prueba ausente");
  return line.split(";")[0].slice(name.length + 1);
}

isolated("JP01 asistencias e historial sobre PostgreSQL aislado", () => {
  let app: INestApplication;
  let admin: Pool;
  let gateway: Pool;
  let owner: Account;
  let player: Account;
  let outsider: Account;

  async function headers(agent: Agent) {
    const response = await agent.get(api + "/auth/csrf").expect(200);
    return {
      origin,
      "X-XSRF-TOKEN": cookie(response.headers["set-cookie"], "XSRF-TOKEN"),
    };
  }

  async function account() {
    const agent = request.agent(app.getHttpServer());
    const email =
      (process.env.JP02_ISOLATED === "1" ? "jp02-" : "jp01-") +
      randomUUID() +
      "@example.invalid";
    const password = "jp01-isolated-test-password";
    const registrationHeaders = await headers(agent);
    await agent
      .post(api + "/auth/registro")
      .set(registrationHeaders)
      .send({
        email,
        password,
        nombres: "JP01",
        apellidos: "Prueba",
        nombre_publico: "Jugador JP01",
      })
      .expect(201);
    const loginHeaders = await headers(agent);
    const response = await agent
      .post(api + "/auth/login")
      .set(loginHeaders)
      .send({ email, password })
      .expect(200);
    const { rows } = await admin.query(
      "SELECT id FROM public.usuarios WHERE email=$1",
      [email],
    );
    return {
      agent,
      id: rows[0].id as string,
      token: cookie(response.headers["set-cookie"], "sp_session"),
    };
  }

  // Historical fixtures exist only in the disposable cluster. Runtime commands retain all triggers.
  async function fixture(
    options: {
      state?: string;
      registration?: string;
      start?: Date;
      end?: Date;
      cancelledAt?: Date;
      actor?: Account;
    } = {},
  ) {
    const encounter = randomUUID();
    const registration = randomUUID();
    const start = options.start ?? new Date(Date.now() - 7200000);
    const end = options.end ?? new Date(start.getTime() + 3600000);
    const client = await admin.connect();
    try {
      await client.query("BEGIN");
      await client.query("SET LOCAL session_replication_role=replica");
      await client.query(
        `INSERT INTO public.encuentros(id,organizador_id,actividad_id,lugar_id,titulo,
        inicio_en,termino_en,cierre_postulaciones_en,max_participantes,vacantes_ofertadas,estado,publicado_en)
        VALUES($1,$2,'20000000-0000-4000-8000-000000000001','20000000-0000-4000-8000-000000000003',
        'HistÃ³rico sintÃ©tico JP01',$3,$4,$3,10,2,$5,$6)`,
        [
          encounter,
          owner.id,
          start,
          end,
          options.state ?? "FINALIZADO",
          new Date(start.getTime() - 86400000),
        ],
      );
      await client.query(
        `INSERT INTO public.inscripciones(id,encuentro_id,usuario_id,estado,postulada_en,
        confirmada_en,resuelta_en,resuelta_por,cancelada_en) VALUES($1,$2,$3,$4,$5,$6,$6,$7,$8)`,
        [
          registration,
          encounter,
          (options.actor ?? player).id,
          options.registration ?? "CONFIRMADA",
          new Date(start.getTime() - 86400000),
          new Date(start.getTime() - 43200000),
          owner.id,
          options.cancelledAt ?? null,
        ],
      );
      await client.query("COMMIT");
    } catch (error) {
      await client.query("ROLLBACK");
      throw error;
    } finally {
      client.release();
    }
    return { encounter, registration };
  }

  async function record(agent: Agent, id: string, estado: string) {
    const csrfHeaders = await headers(agent);
    return agent
      .put(api + "/postulaciones/" + id + "/asistencia")
      .set(csrfHeaders)
      .send({ estado });
  }

  beforeAll(async () => {
    if (!process.env.DATABASE_FIXTURE_URL)
      throw new Error("Se requiere el arnÃ©s aislado JP01");
    admin = new Pool({ connectionString: process.env.DATABASE_FIXTURE_URL });
    gateway = new Pool({
      connectionString: process.env.DATABASE_AUTH_URL,
      max: 1,
    });
    app = (
      await Test.createTestingModule({ imports: [AppModule] }).compile()
    ).createNestApplication({ logger: false });
    configureHttp(app);
    await app.init();
    owner = await account();
    player = await account();
    outsider = await account();
  });
  afterAll(async () => {
    await gateway?.end();
    await admin?.end();
    await app?.close();
  });

  it("registra presencia despuÃ©s del tÃ©rmino, permite reintentar y atribuye un Ãºnico evento", async () => {
    const f = await fixture();
    const path = api + "/encuentros/" + f.encounter + "/asistencias";
    expect((await owner.agent.get(path).expect(200)).body[0].estado).toBe(
      "SIN_VERIFICAR",
    );
    expect((await record(owner.agent, f.registration, "PRESENTE")).status).toBe(
      200,
    );
    expect((await record(owner.agent, f.registration, "PRESENTE")).status).toBe(
      200,
    );
    expect((await record(owner.agent, f.registration, "AUSENTE")).status).toBe(
      409,
    );
    const { rows } = await admin.query(
      `SELECT a.usuario_id,a.rol_conexion,a.rol_ejecucion FROM public.auditoria a
      JOIN public.asistencias s ON s.id=a.entidad_id WHERE s.inscripcion_id=$1 AND a.entidad='asistencias'`,
      [f.registration],
    );
    expect(rows).toEqual([
      {
        usuario_id: owner.id,
        rol_conexion: "salepichanga_auth_gateway",
        rol_ejecucion: "salepichanga_owner",
      },
    ]);
    const mine = await player.agent.get(api + "/mis-asistencias").expect(200);
    expect(mine.body).toEqual(
      expect.arrayContaining([
        expect.objectContaining({
          inscripcion_id: f.registration,
          estado: "PRESENTE",
        }),
      ]),
    );
  });

  it("aplica sesiÃ³n, propiedad, CSRF y validaciÃ³n de DTO sin exponer notas privadas", async () => {
    const f = await fixture();
    await request(app.getHttpServer())
      .get(api + "/mi-historial")
      .expect(401);
    await owner.agent
      .put(api + "/postulaciones/" + f.registration + "/asistencia")
      .send({ estado: "PRESENTE" })
      .expect(403);
    expect(
      (await record(player.agent, f.registration, "PRESENTE")).status,
    ).toBe(403);
    expect(
      (await record(outsider.agent, f.registration, "PRESENTE")).status,
    ).toBe(403);
    expect(
      (await record(owner.agent, f.registration, "EN_REVISION")).status,
    ).toBe(400);
    expect((await record(owner.agent, randomUUID(), "PRESENTE")).status).toBe(
      404,
    );
    const invalidHeaders = await headers(owner.agent);
    await owner.agent
      .put(api + "/postulaciones/" + f.registration + "/asistencia")
      .set(invalidHeaders)
      .send({ estado: "PRESENTE", registrada_por: player.id })
      .expect(400);
    await outsider.agent
      .get(api + "/encuentros/" + f.encounter + "/asistencias")
      .expect(403);
    const summary = await player.agent.get(api + "/mi-historial").expect(200);
    expect(Object.keys(summary.body).sort()).toEqual([
      "ausentes",
      "bajas",
      "bajas_mismo_dia",
      "bajas_ultimas_4_horas",
      "estado",
      "presentes",
    ]);
  });

  it("cuenta ausencias definitivas y excluye registros sin verificar o en revisiÃ³n", async () => {
    const before = (await player.agent.get(api + "/mi-historial").expect(200))
      .body;
    const absent = await fixture();
    expect(
      (await record(owner.agent, absent.registration, "AUSENTE")).status,
    ).toBe(200);
    const pending = await fixture();
    await admin.query(
      "INSERT INTO public.asistencias(inscripcion_id) VALUES($1)",
      [pending.registration],
    );
    const disputed = await fixture();
    await admin.query(
      `INSERT INTO public.asistencias(inscripcion_id,estado,registrada_por,registrada_en,
      revision_solicitada_en,motivo_revision,observaciones)
      VALUES($1,'EN_REVISION',$2,clock_timestamp(),clock_timestamp(),'Fixture de disputa existente','Nota privada')`,
      [disputed.registration, owner.id],
    );
    const after = (await player.agent.get(api + "/mi-historial").expect(200))
      .body;
    expect(after.ausentes).toBe(before.ausentes + 1);
    expect(after.presentes).toBe(before.presentes);
    expect(
      (await record(owner.agent, disputed.registration, "PRESENTE")).status,
    ).toBe(409);
  });

  it.each([
    "PENDIENTE",
    "RECHAZADA",
    "RETIRADA",
    "BAJA_JUGADOR",
    "CANCELADA_PARTIDO",
  ])("rechaza asistencia de inscripciÃ³n %s", async (registration) => {
    const f = await fixture({ registration });
    expect((await record(owner.agent, f.registration, "AUSENTE")).status).toBe(
      409,
    );
  });

  it("rechaza partidos cancelados, sin finalizar y futuros", async () => {
    for (const state of ["CANCELADO", "PUBLICADO"]) {
      const f = await fixture({ state });
      expect(
        (await record(owner.agent, f.registration, "AUSENTE")).status,
      ).toBe(409);
    }
    const future = await fixture({ start: new Date(Date.now() + 3600000) });
    expect(
      (await record(owner.agent, future.registration, "PRESENTE")).status,
    ).toBe(409);
  });

  it("serializa resultados contradictorios y revierte asistencia y auditorÃ­a junto a la transacciÃ³n", async () => {
    const f = await fixture();
    const concurrentHeaders = await headers(owner.agent);
    const makeRequest = (estado: string) =>
      owner.agent
        .put(api + "/postulaciones/" + f.registration + "/asistencia")
        .set(concurrentHeaders)
        .send({ estado });
    const results = await Promise.all([
      makeRequest("PRESENTE"),
      makeRequest("AUSENTE"),
    ]);
    expect(results.map((r) => r.status).sort()).toEqual([200, 409]);
    const other = await fixture();
    const client = await gateway.connect();
    try {
      await client.query("BEGIN");
      await client.query("SELECT sp_enc.attendance_record($1,$2,'PRESENTE')", [
        owner.token,
        other.registration,
      ]);
      await client.query("ROLLBACK");
      expect(
        (
          await admin.query(
            "SELECT id FROM public.asistencias WHERE inscripcion_id=$1",
            [other.registration],
          )
        ).rowCount,
      ).toBe(0);
      expect(
        (
          await client.query("SELECT sp_enc.my_attendance_summary($1) item", [
            player.token,
          ])
        ).rows[0].item.estado,
      ).toBe("CON_HISTORIAL");
    } finally {
      client.release();
    }
    expect(
      (await admin.query("SELECT * FROM sp_enc.audit_context")).rowCount,
    ).toBe(0);
  });

  it("incluye el umbral exacto de cuatro horas, excluye cancelaciones del partido y conecta el historial a postulantes", async () => {
    const start = new Date(Date.now() + 7200000);
    for (const seconds of [14400, 14399, 14401]) {
      const f = await fixture({
        state: "PUBLICADO",
        registration: "BAJA_JUGADOR",
        actor: outsider,
        start,
        cancelledAt: new Date(start.getTime() - seconds * 1000),
      });
      const list = await owner.agent
        .get(api + "/encuentros/" + f.encounter + "/postulaciones")
        .expect(200);
      expect(list.body[0].baja).toMatchObject({
        anticipacion_segundos: seconds,
        ultimo_momento: seconds <= 14400,
      });
    }
    await fixture({
      state: "CANCELADO",
      registration: "BAJA_JUGADOR",
      actor: outsider,
      start,
      cancelledAt: new Date(start.getTime() - 1000),
    });
    const summary = await outsider.agent.get(api + "/mi-historial").expect(200);
    expect(summary.body).toMatchObject({
      bajas: 3,
      bajas_ultimas_4_horas: 2,
      presentes: 0,
      ausentes: 0,
    });
    const next = await fixture({
      state: "PUBLICADO",
      registration: "PENDIENTE",
      actor: outsider,
      start,
    });
    const list = await owner.agent
      .get(api + "/encuentros/" + next.encounter + "/postulaciones")
      .expect(200);
    expect(list.body[0].historial_asistencia).toEqual(summary.body);
    expect(JSON.stringify(list.body)).not.toMatch(
      /email|telefono|observaciones|motivo_revision/,
    );
    await fixture({
      state: "PUBLICADO",
      registration: "BAJA_JUGADOR",
      actor: outsider,
      start: new Date("2030-01-02T04:00:00Z"),
      cancelledAt: new Date("2030-01-02T02:00:00Z"),
    });
    const midnight = await outsider.agent
      .get(api + "/mi-historial")
      .expect(200);
    expect(midnight.body.bajas_mismo_dia).toBe(summary.body.bajas_mismo_dia);
  });

  const jp02 = process.env.JP02_ISOLATED === "1" ? it : it.skip;
  async function incident(
    agent: Agent,
    encounter: string,
    category = "CONDUCTA_INADECUADA",
  ) {
    const csrf = await headers(agent);
    return agent
      .post(api + "/encuentros/" + encounter + "/reportes")
      .set(csrf)
      .send({
        jugador_id: player.id,
        categoria: category,
        descripcion: "Incidente sintÃ©tico del partido",
      });
  }
  async function reply(
    agent: Agent,
    id: string,
    description = "Esta es mi versiÃ³n",
  ) {
    const csrf = await headers(agent);
    return agent
      .post(api + "/reportes/" + id + "/replica")
      .set(csrf)
      .send({ descripcion: description });
  }
  jp02(
    "registra solo el organizador, conserva la rÃ©plica y evita duplicados",
    async () => {
      const f = await fixture();
      expect((await incident(owner.agent, f.encounter)).status).toBe(409);
      expect(
        (await record(owner.agent, f.registration, "PRESENTE")).status,
      ).toBe(200);
      expect((await incident(player.agent, f.encounter)).status).toBe(403);
      const created = await incident(owner.agent, f.encounter);
      expect(created.status).toBe(201);
      expect((await incident(owner.agent, f.encounter)).body.id).toBe(
        created.body.id,
      );
      expect((await reply(outsider.agent, created.body.id)).status).toBe(403);
      expect((await reply(player.agent, created.body.id)).status).toBe(200);
      expect((await reply(player.agent, created.body.id)).status).toBe(200);
      expect(
        (await reply(player.agent, created.body.id, "Otra versiÃ³n")).status,
      ).toBe(409);
      await outsider.agent
        .get(api + "/encuentros/" + f.encounter + "/reportes")
        .expect(403);
      const ownReports = await owner.agent
        .get(api + "/encuentros/" + f.encounter + "/reportes")
        .expect(200);
      expect(ownReports.body[0].id).toBe(created.body.id);
      const mine = await player.agent.get(api + "/mis-incidentes").expect(200);
      expect(mine.body).toEqual(
        expect.arrayContaining([
          expect.objectContaining({
            id: created.body.id,
            replica: "Esta es mi versiÃ³n",
            puede_replicar: false,
          }),
        ]),
      );
      const context = await fixture({
        state: "PUBLICADO",
        registration: "PENDIENTE",
      });
      const history = await owner.agent
        .get(api + "/postulaciones/" + context.registration + "/incidentes")
        .expect(200);
      expect(history.body[0].id).toBe(created.body.id);
      await outsider.agent
        .get(api + "/postulaciones/" + context.registration + "/incidentes")
        .expect(403);
      const candidates = await owner.agent
        .get(api + "/encuentros/" + context.encounter + "/postulaciones")
        .expect(200);
      expect(candidates.body[0].incidentes_reportados).toBe(1);
      const audit = await admin.query(
        "SELECT usuario_id FROM public.auditoria WHERE entidad='reportes' AND entidad_id=$1 ORDER BY creado_en",
        [created.body.id],
      );
      expect(audit.rows.map((x) => x.usuario_id)).toEqual([
        owner.id,
        player.id,
      ]);
    },
  );
  jp02(
    "rechaza rÃ©plicas para violencia fÃ­sica, exige CSRF y mantiene los reportes privados",
    async () => {
      const f = await fixture();
      expect(
        (await record(owner.agent, f.registration, "PRESENTE")).status,
      ).toBe(200);
      const created = await incident(
        owner.agent,
        f.encounter,
        "AGRESION_FISICA",
      );
      expect(created.status).toBe(201);
      expect((await reply(player.agent, created.body.id)).status).toBe(409);
      await owner.agent
        .post(api + "/encuentros/" + f.encounter + "/reportes")
        .send({})
        .expect(403);
      await request(app.getHttpServer())
        .get(api + "/mis-incidentes")
        .expect(401);
      const mine = await player.agent.get(api + "/mis-incidentes").expect(200);
      expect(
        mine.body.find((x: { id: string }) => x.id === created.body.id)
          .puede_replicar,
      ).toBe(false);
      expect(JSON.stringify(mine.body)).not.toMatch(
        /email|telefono|password|resolucion/,
      );
      await expect(
        gateway.query("SELECT * FROM public.reportes"),
      ).rejects.toMatchObject({ code: "42501" });
      expect(
        (await admin.query("SELECT * FROM sp_enc.audit_context")).rowCount,
      ).toBe(0);
    },
  );

  it("mantiene los privilegios mÃ­nimos y rechaza sesiones revocadas", async () => {
    await expect(
      gateway.query("SELECT * FROM public.asistencias"),
    ).rejects.toMatchObject({ code: "42501" });
    await expect(
      gateway.query("SELECT sp_enc.attendance_summary($1)", [player.id]),
    ).rejects.toMatchObject({ code: "42501" });
    await admin.query(
      "UPDATE public.sesiones SET revocada_en=clock_timestamp() WHERE usuario_id=$1",
      [outsider.id],
    );
    await outsider.agent.get(api + "/mi-historial").expect(401);
  });
});
