import { INestApplication } from "@nestjs/common";
import { Test } from "@nestjs/testing";
import { randomUUID } from "node:crypto";
import { Pool } from "pg";
import request from "supertest";
import { AppModule } from "../src/app.module";
import { configureHttp } from "../src/common/http";
import { Registration } from "../src/modules/registrations/registrations.service";

const y04 = process.env.Y04_ISOLATED === "1" ? describe : describe.skip;
const origin = "http://127.0.0.1:4000";
const api = "/api/v1";
const activity = "20000000-0000-4000-8000-000000000001";
const place = "20000000-0000-4000-8000-000000000003";
type Agent = ReturnType<typeof request.agent>;
type Account = { agent: Agent; token: string };

function cookie(headers: string[] | string, name: string) {
  const value = [headers].flat().find((line) => line.startsWith(name + "="));
  if (!value) throw new Error("Cookie de prueba ausente");
  return value.split(";")[0].slice(name.length + 1);
}

y04("Y04 Postulaciones HTTP y concurrencia PostgreSQL", () => {
  let app: INestApplication;
  let owner: Account;
  let one: Account;
  let two: Account;
  let db: Pool;
  async function prepare(agent: Agent) {
    const csrf = await agent.get(api + "/auth/csrf").expect(200);
    return {
      origin,
      "X-XSRF-TOKEN": cookie(csrf.headers["set-cookie"], "XSRF-TOKEN"),
    };
  }
  async function post(agent: Agent, path: string, body: object = {}) {
    const headers = await prepare(agent);
    return agent
      .post(api + path)
      .set(headers)
      .send(body);
  }
  async function account() {
    const agent = request.agent(app.getHttpServer());
    const email = "y04-" + randomUUID() + "@example.invalid";
    const password = "y04-isolated-fixture-password";
    const register = await post(agent, "/auth/registro", {
      email,
      password,
      nombres: "Y04",
      apellidos: "Prueba",
      nombre_publico: "Jugador Y04",
    });
    expect(register.status).toBe(201);
    const login = await post(agent, "/auth/login", { email, password });
    expect(login.status).toBe(200);
    return { agent, token: cookie(login.headers["set-cookie"], "sp_session") };
  }
  async function encounter(vacancies = 1) {
    const created = await post(owner.agent, "/encuentros", {
      titulo: "Encuentro prueba Y04",
      actividad_id: activity,
      lugar_id: place,
      inicio_en: new Date(Date.now() + 86400000).toISOString(),
      termino_en: new Date(Date.now() + 93600000).toISOString(),
      max_participantes: 10,
      vacantes_ofertadas: vacancies,
      instrucciones_privadas: "dato privado de recinto",
    });
    expect(created.status).toBe(201);
    const id = created.body.id as string;
    expect(
      (await post(owner.agent, "/encuentros/" + id + "/publicar")).status,
    ).toBe(200);
    return id;
  }
  const registerPath = (id: string) => "/encuentros/" + id + "/postulaciones";
  const commandPath = (id: string, action: string) =>
    "/postulaciones/" + id + "/" + action;
  async function apply(person: Account, id: string) {
    const response = await post(person.agent, registerPath(id), {
      mensaje: "hola",
    });
    expect(response.status).toBe(201);
    return response.body as Registration;
  }

  beforeAll(async () => {
    const module = await Test.createTestingModule({
      imports: [AppModule],
    }).compile();
    app = module.createNestApplication({ logger: false });
    configureHttp(app);
    await app.init();
    owner = await account();
    one = await account();
    two = await account();
    db = new Pool({ connectionString: process.env.DATABASE_AUTH_URL, max: 4 });
  });
  afterAll(async () => {
    await db?.end();
    await app?.close();
  });

  it("usa la invitación para postular, aplica CSRF e identidad y filtra los datos del organizador", async () => {
    const id = await encounter(2);
    const invite = await post(owner.agent, "/encuentros/" + id + "/invitacion");
    expect(invite.body.ruta).toBe("/encuentros/" + id);
    const before = await one.agent.get(api + invite.body.ruta).expect(200);
    expect(before.body.cupos).toBe(2);
    expect(before.body).not.toHaveProperty("instrucciones_privadas");
    await one.agent
      .post(api + registerPath(id))
      .send({})
      .expect(403);
    expect((await post(owner.agent, registerPath(id))).status).toBe(403);
    expect(
      (await post(one.agent, registerPath(id), { estado: "CONFIRMADA" }))
        .status,
    ).toBe(400);
    expect((await post(one.agent, registerPath(randomUUID()))).status).toBe(
      404,
    );
    const row = await apply(one, id);
    expect(row.estado).toBe("PENDIENTE");
    const duplicate = await post(one.agent, registerPath(id), {
      mensaje: "otro",
    });
    expect(duplicate.status).toBe(200);
    expect(duplicate.body.id).toBe(row.id);
    expect(
      (await one.agent.get(api + "/encuentros/" + id).expect(200)).body.cupos,
    ).toBe(2);
    await two.agent.get(api + registerPath(id)).expect(403);
    const selected = await owner.agent
      .get(api + registerPath(id))
      .query({ estado: "PENDIENTE" })
      .expect(200);
    expect(selected.body).toHaveLength(1);
    expect(selected.body[0]).toMatchObject({
      id: row.id,
      mensaje: "hola",
      historial_asistencia:
        process.env.JP01_ISOLATED === "1"
          ? {
              estado: "SIN_HISTORIAL",
              presentes: 0,
              ausentes: 0,
              bajas: 0,
              bajas_ultimas_4_horas: 0,
              bajas_mismo_dia: 0,
            }
          : { estado: "PENDIENTE_INTEGRACION" },
    });
    expect(selected.body[0]).not.toHaveProperty("email");
    expect(selected.body[0]).not.toHaveProperty("usuario_id");
    const mine = await one.agent.get(api + "/mis-postulaciones").expect(200);
    expect(mine.body).toEqual(
      expect.arrayContaining([
        expect.objectContaining({ id: row.id, acciones: ["retirar"] }),
      ]),
    );
    expect(
      (await two.agent.get(api + "/mis-postulaciones").expect(200)).body,
    ).not.toEqual(
      expect.arrayContaining([expect.objectContaining({ id: row.id })]),
    );
  });

  it("protege rechazo y retiro, mantiene efectos idempotentes y rechaza transiciones terminales", async () => {
    const id = await encounter(2);
    const first = await apply(one, id);
    const second = await apply(two, id);
    expect(
      (await post(two.agent, commandPath(first.id, "retirar"))).status,
    ).toBe(403);
    expect(
      (await post(one.agent, commandPath(second.id, "rechazar"))).status,
    ).toBe(403);
    expect(
      (await post(one.agent, commandPath(first.id, "retirar"))).body.estado,
    ).toBe("RETIRADA");
    expect(
      (await post(one.agent, commandPath(first.id, "retirar"))).body.estado,
    ).toBe("RETIRADA");
    expect(
      (await post(owner.agent, commandPath(first.id, "aceptar"))).status,
    ).toBe(409);
    expect(
      (await post(owner.agent, commandPath(second.id, "rechazar"))).body.estado,
    ).toBe("RECHAZADA");
    expect(
      (await post(owner.agent, commandPath(second.id, "aceptar"))).status,
    ).toBe(409);
    expect((await post(one.agent, registerPath(id))).status).toBe(409);
    expect(
      (await one.agent.get(api + "/encuentros/" + id).expect(200)).body.cupos,
    ).toBe(2);
  });

  it("serializa postulaciones y confirmaciones con dos conexiones físicas y recupera un cupo", async () => {
    const id = await encounter();
    const first = await db.connect();
    const second = await db.connect();
    const command = (
      client: typeof first,
      token: string,
      operation: string,
      resource: string,
    ) =>
      client
        .query<{ item: Registration & { creada?: boolean } }>(
          "SELECT sp_enc.registration_command($1,$2,$3,$4) AS item",
          [token, operation, resource, null],
        )
        .then((result) => result.rows[0].item);
    try {
      const pids = await Promise.all([
        first.query("SELECT pg_backend_pid() AS pid"),
        second.query("SELECT pg_backend_pid() AS pid"),
      ]);
      expect(pids[0].rows[0].pid).not.toBe(pids[1].rows[0].pid);
      const results = await Promise.all([
        command(first, one.token, "postular", id),
        command(second, one.token, "postular", id),
      ]);
      expect(results[0].id).toBe(results[1].id);
      expect(results.map((row) => Number(row.creada)).sort()).toEqual([0, 1]);
      const rival = await command(second, two.token, "postular", id);
      const confirmations = await Promise.allSettled([
        command(first, owner.token, "aceptar", results[0].id),
        command(second, owner.token, "aceptar", rival.id),
      ]);
      expect(
        confirmations.filter((item) => item.status === "fulfilled"),
      ).toHaveLength(1);
      const failure = confirmations.find((item) => item.status === "rejected");
      expect(failure).toMatchObject({ reason: { code: "P0001" } });
      const winner = confirmations.find((item) => item.status === "fulfilled");
      if (!winner) throw new Error("Falta confirmación");
      const confirmed = winner.value.id;
      const player = confirmed === rival.id ? two : one;
      expect(
        (await post(owner.agent, commandPath(confirmed, "aceptar"))).body
          .estado,
      ).toBe("CONFIRMADA");
      expect(
        (await post(player.agent, commandPath(confirmed, "retirar"))).status,
      ).toBe(409);
      expect(
        (await one.agent.get(api + "/encuentros/" + id).expect(200)).body.cupos,
      ).toBe(0);
      const available = await one.agent.get(api + "/encuentros").expect(200);
      expect(available.body).not.toEqual(
        expect.arrayContaining([expect.objectContaining({ id })]),
      );
      expect(
        (await post(owner.agent, commandPath(confirmed, "dar-de-baja"))).status,
      ).toBe(403);
      expect(
        (await post(player.agent, commandPath(confirmed, "dar-de-baja"))).body
          .estado,
      ).toBe("BAJA_JUGADOR");
      expect(
        (await post(player.agent, commandPath(confirmed, "dar-de-baja"))).body
          .estado,
      ).toBe("BAJA_JUGADOR");
      expect(
        (await one.agent.get(api + "/encuentros/" + id).expect(200)).body.cupos,
      ).toBe(1);
      const reopened = await one.agent.get(api + "/encuentros").expect(200);
      expect(reopened.body).toEqual(
        expect.arrayContaining([expect.objectContaining({ id })]),
      );
    } finally {
      first.release();
      second.release();
    }
  });

  it("revierte cambios, rechaza credenciales inválidas y preserva estado tras reutilizar conexión", async () => {
    const id = await encounter(2);
    const client = await db.connect();
    try {
      await client.query("BEGIN");
      const result = await client.query<{ item: Registration }>(
        "SELECT sp_enc.registration_command($1,'postular',$2,NULL) AS item",
        [one.token, id],
      );
      expect(result.rows[0].item.estado).toBe("PENDIENTE");
      await client.query("ROLLBACK");
      await expect(
        client.query(
          "SELECT sp_enc.registration_command($1,'postular',$2,NULL)",
          [randomUUID(), id],
        ),
      ).rejects.toMatchObject({ code: "28000" });
      const created = await apply(two, id);
      const list = await owner.agent.get(api + registerPath(id)).expect(200);
      expect(list.body.map((item: Registration) => item.id)).toEqual([
        created.id,
      ]);
      expect(
        (await post(owner.agent, "/encuentros/" + id + "/cerrar")).status,
      ).toBe(200);
      expect(
        (await post(owner.agent, commandPath(created.id, "aceptar"))).status,
      ).toBe(409);
      expect((await post(one.agent, registerPath(id))).status).toBe(409);
    } finally {
      await client.query("ROLLBACK");
      client.release();
    }
  });

  it("serializa confirmación con cierre, cancelación y retiro; una baja habilita la siguiente confirmación", async () => {
    const first = await db.connect();
    const second = await db.connect();
    const run = (
      conn: typeof first,
      kind: "registration" | "encounter",
      token: string,
      action: string,
      id: string,
    ) =>
      conn
        .query<{ item: Registration }>(
          kind === "registration"
            ? "SELECT sp_enc.registration_command($1,$2,$3,NULL) AS item"
            : "SELECT sp_enc.command($1,$2,$3,jsonb_build_object('motivo','fixture Y04')) AS item",
          [token, action, id],
        )
        .then((result) => result.rows[0].item);
    async function race(
      hold: () => Promise<unknown>,
      compete: () => Promise<Registration>,
    ) {
      const secondPid = (
        await second.query<{ pid: number }>("SELECT pg_backend_pid() AS pid")
      ).rows[0].pid;
      await first.query("BEGIN");
      try {
        await hold();
        const competing = compete().then(
          (item) => ({ item }),
          (error: unknown) => ({ error }),
        );
        let observed = false;
        for (let attempt = 0; attempt < 30; attempt++) {
          await first.query("SELECT pg_stat_clear_snapshot()");
          const {
            rows: [state],
          } = await first.query<{ wait_event_type: string | null }>(
            "SELECT wait_event_type FROM pg_stat_activity WHERE pid=$1",
            [secondPid],
          );
          if (state?.wait_event_type === "Lock") {
            observed = true;
            break;
          }
          await new Promise((resolve) => setTimeout(resolve, 10));
        }
        expect(observed).toBe(true);
        await first.query("COMMIT");
        return await competing;
      } catch (error) {
        await first.query("ROLLBACK");
        throw error;
      }
    }
    try {
      for (const action of ["cerrar", "cancelar"]) {
        const id = await encounter();
        const pending = await apply(one, id);
        const end = await race(
          () => run(first, "encounter", owner.token, action, id),
          () => run(second, "registration", owner.token, "aceptar", pending.id),
        );
        expect(end).toMatchObject({ error: { code: "23514" } });
        const actual = await one.agent
          .get(api + "/mis-postulaciones")
          .expect(200);
        expect(actual.body).toEqual(
          expect.arrayContaining([
            expect.objectContaining({
              id: pending.id,
              estado: action === "cerrar" ? "VENCIDA" : "CANCELADA_PARTIDO",
            }),
          ]),
        );
      }

      const withdrawnId = await encounter();
      const withdrawn = await apply(one, withdrawnId);
      const afterWithdrawal = await race(
        () => run(first, "registration", one.token, "retirar", withdrawn.id),
        () => run(second, "registration", owner.token, "aceptar", withdrawn.id),
      );
      expect(afterWithdrawal).toMatchObject({ error: { code: "23514" } });

      const id = await encounter();
      const previous = await apply(one, id);
      const next = await apply(two, id);
      await run(first, "registration", owner.token, "aceptar", previous.id);
      const vacancy = await race(
        () => run(first, "registration", one.token, "dar-de-baja", previous.id),
        () => run(second, "registration", owner.token, "aceptar", next.id),
      );
      expect(vacancy).toMatchObject({
        item: { id: next.id, estado: "CONFIRMADA" },
      });
      expect(
        (await one.agent.get(api + "/encuentros/" + id).expect(200)).body.cupos,
      ).toBe(0);
      expect(
        (await post(owner.agent, "/encuentros/" + id + "/cerrar")).status,
      ).toBe(200);
      expect(
        (await post(two.agent, commandPath(next.id, "dar-de-baja"))).body
          .estado,
      ).toBe("BAJA_JUGADOR");
      const closed = await one.agent.get(api + "/encuentros/" + id).expect(200);
      expect(closed.body.convocatoria).toBe("CERRADA");
    } finally {
      first.release();
      second.release();
    }
  });

  it("acepta dos altas simultáneas y se recupera de un timeout de bloqueo real", async () => {
    const simultaneous = await encounter(2);
    const blocked = await encounter();
    const first = await db.connect();
    const second = await db.connect();
    const call = (client: typeof first, token: string, encounterId: string) =>
      client
        .query<{ item: Registration }>(
          "SELECT sp_enc.registration_command($1,'postular',$2,NULL) AS item",
          [token, encounterId],
        )
        .then((result) => result.rows[0].item);
    try {
      const results = await Promise.all([
        call(first, one.token, simultaneous),
        call(second, two.token, simultaneous),
      ]);
      expect(results[0].id).not.toBe(results[1].id);
      expect(results.map((row) => row.estado)).toEqual([
        "PENDIENTE",
        "PENDIENTE",
      ]);
      await first.query("BEGIN");
      const pending = await call(first, one.token, blocked);
      await second.query("SET lock_timeout='100ms'");
      await expect(call(second, two.token, blocked)).rejects.toMatchObject({
        code: "55P03",
      });
      await first.query("COMMIT");
      const recovered = await call(second, two.token, blocked);
      expect(recovered.id).not.toBe(pending.id);
      expect(recovered.estado).toBe("PENDIENTE");
    } finally {
      await first.query("ROLLBACK");
      await second.query("RESET lock_timeout");
      first.release();
      second.release();
    }
  });
});
