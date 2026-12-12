import { INestApplication } from "@nestjs/common";
import { ConfigService } from "@nestjs/config";
import { Test } from "@nestjs/testing";
import request from "supertest";
import { configureHttp } from "../src/common/http";
import { PrismaService } from "../src/database/prisma.service";
import { HealthController } from "../src/modules/health/health.controller";

describe("health HTTP", () => {
  let app: INestApplication;
  const checkConnection = jest.fn();

  beforeAll(async () => {
    const module = await Test.createTestingModule({
      controllers: [HealthController],
      providers: [
        { provide: PrismaService, useValue: { checkConnection } },
        {
          provide: ConfigService,
          useValue: new ConfigService({
            NODE_ENV: "test",
            CORS_ORIGINS: ["https://allowed.example"],
          }),
        },
      ],
    }).compile();
    app = module.createNestApplication({ logger: false });
    configureHttp(app);
    await app.init();
  });

  afterAll(async () => app?.close());

  it("returns only readiness and provides a server-generated ID", async () => {
    checkConnection.mockResolvedValueOnce(undefined);
    const reply = await request(app.getHttpServer())
      .get("/api/v1/health")
      .set("x-request-id", "untrusted")
      .set("origin", "https://allowed.example")
      .expect(200, { status: "ok" });
    expect(reply.headers["x-request-id"]).toMatch(/^[0-9a-f-]{36}$/);
    expect(reply.headers["access-control-allow-origin"]).toBe(
      "https://allowed.example",
    );
  });

  it("returns generic 503 and omits CORS for unknown origins", async () => {
    checkConnection.mockRejectedValueOnce(new Error("private database detail"));
    const reply = await request(app.getHttpServer())
      .get("/api/v1/health")
      .set("origin", "https://denied.example")
      .expect(503);
    expect(reply.body).toEqual({
      statusCode: 503,
      code: "UNAVAILABLE",
      requestId: reply.headers["x-request-id"],
    });
    expect(reply.headers["access-control-allow-origin"]).toBeUndefined();
  });

  it("keeps the health prefix and disables Swagger in test mode", async () => {
    await request(app.getHttpServer()).get("/health").expect(404);
    await request(app.getHttpServer()).get("/api/v1/docs").expect(404);
  });
});
