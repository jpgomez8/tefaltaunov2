import { INestApplication } from "@nestjs/common";
import { Test } from "@nestjs/testing";
import { Pool } from "pg";
import request from "supertest";
import { AppModule } from "../src/app.module";
import { configureHttp } from "../src/common/http";
import { PrismaService } from "../src/database/prisma.service";

describe("PostgreSQL C012 en Docker", () => {
  let app: INestApplication;
  let pool: Pool;

  beforeAll(async () => {
    const module = await Test.createTestingModule({
      imports: [AppModule],
    }).compile();
    app = module.createNestApplication({ logger: false });
    configureHttp(app);
    await app.init();
    pool = new Pool({
      connectionString: process.env.DATABASE_RUNTIME_URL,
      connectionTimeoutMillis: 3000,
    });
  });

  afterAll(async () => {
    await pool?.end();
    await app?.close();
  });

  it("verifica health contra PostgreSQL y ejecuta la consulta parametrizada con un UUID ausente", async () => {
    await request(app.getHttpServer())
      .get("/api/v1/health")
      .expect(200, { status: "ok" });
    const prisma = app.get(PrismaService);
    await expect(
      prisma.consultarCuposPublicados("00000000-0000-0000-0000-000000000000"),
    ).resolves.toBeNull();
  });

  it("verifica el rol, los 12 objetos de tabla y la ACL en el servidor", async () => {
    const {
      rows: [result],
    } = await pool.query(`
      SELECT current_user AS login, current_database() AS db,
        (SELECT count(*)::int FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
          WHERE n.nspname = 'public' AND c.relkind IN ('r','p')) AS tables,
        (SELECT count(*)::int FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
          WHERE n.nspname = 'public' AND c.relkind IN ('r','p')
          AND (has_table_privilege(c.oid, 'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER')
            OR has_any_column_privilege(c.oid, 'SELECT,INSERT,UPDATE,REFERENCES'))) AS permitted_tables,
        (SELECT array_agg(p.proname::text ORDER BY p.proname) FROM pg_proc p
          JOIN pg_namespace n ON n.oid = p.pronamespace
          WHERE n.nspname = 'public' AND has_function_privilege(p.oid, 'EXECUTE')) AS executable,
        has_function_privilege('public.consultar_cupos_publicados(uuid)', 'EXECUTE') AS exact_signature,
        pg_has_role('salepichanga_owner', 'MEMBER') AS owner_member,
        pg_has_role('salepichanga_consulta_cupos', 'MEMBER') AS executor_member
    `);
    expect(result).toEqual({
      login: "comunidad_deportiva_app",
      db: "salepichanga_db",
      tables: 12,
      permitted_tables: 0,
      executable: ["consultar_cupos_publicados"],
      exact_signature: true,
      owner_member: false,
      executor_member: false,
    });
    await expect(
      pool.query("SELECT 1 FROM public.usuarios LIMIT 0"),
    ).rejects.toMatchObject({ code: "42501" });
  });
});
