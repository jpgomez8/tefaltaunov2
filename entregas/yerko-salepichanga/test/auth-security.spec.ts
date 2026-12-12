import {
  BadRequestException,
  ExecutionContext,
  ForbiddenException,
} from "@nestjs/common";
import { ConfigService } from "@nestjs/config";
import { plainToInstance } from "class-transformer";
import { validate } from "class-validator";
import { canAccessResource } from "../src/common/resource-authorization";
import { validateEnvironment } from "../src/config/environment";
import { RegisterDto } from "../src/modules/auth/auth.dto";
import {
  hashPassword,
  safeReturn,
  verifyPassword,
} from "../src/modules/auth/auth.service";
import { CsrfGuard } from "../src/modules/auth/csrf.guard";
import { validSession } from "../src/modules/sessions/session.service";

describe("Y02 security primitives", () => {
  it("normaliza correo, valida registro y rechaza asignación de rol", async () => {
    const dto = plainToInstance(RegisterDto, {
      nombres: "  Ada  ",
      apellidos: "Test",
      nombre_publico: "Ada",
      email: " ADA@example.org ",
      password: "a-long-local-fixture",
    });
    expect(dto.email).toBe("ada@example.org");
    expect(dto.nombres).toBe("Ada");
    expect(
      await validate(dto, { whitelist: true, forbidNonWhitelisted: true }),
    ).toEqual([]);
    Object.assign(dto, { rol: "ADMIN" });
    expect(
      (await validate(dto, { whitelist: true, forbidNonWhitelisted: true }))[0]
        .property,
    ).toBe("rol");
    expect(
      (
        await validate(
          plainToInstance(RegisterDto, { email: "bad", password: "1" }),
        )
      ).map((e) => e.property),
    ).toEqual(expect.arrayContaining(["email", "password", "nombres"]));
  });

  it("verifica Argon2id con salt diferente y rechaza contraseña incorrecta", async () => {
    const first = await hashPassword("fixture-very-long");
    const second = await hashPassword("fixture-very-long");
    expect(first).toMatch(/^\$argon2id\$/);
    expect(first).not.toBe(second);
    expect(await verifyPassword(first, "fixture-very-long")).toBe(true);
    expect(await verifyPassword(first, "different fixture")).toBe(false);
    expect(await verifyPassword("corrupt", "fixture-very-long")).toBe(false);
  });

  it.each([
    "https://example.org/",
    "//example.org/",
    "/admin",
    "/encuentros/%2fadmin",
    "javascript:alert(1)",
  ])("rechaza retorno %s", (value) =>
    expect(() => safeReturn(value)).toThrow(BadRequestException),
  );

  it("permite solo la ruta relativa de detalle de encuentro", () => {
    const destination = "/encuentros/0f3d69c0-9d3e-4fd2-a231-2b78db10bcf7";
    expect(safeReturn(destination)).toBe(destination);
  });

  it("aplica propietario, participante y moderación como políticas independientes", () => {
    const facts = {
      organizerId: "a",
      participantIds: ["b"],
      moderationAllowed: true,
    };
    expect(
      canAccessResource({ id: "a", rol: "USUARIO" }, "organizer", facts),
    ).toBe(true);
    expect(
      canAccessResource({ id: "b", rol: "USUARIO" }, "participant", facts),
    ).toBe(true);
    expect(
      canAccessResource({ id: "b", rol: "USUARIO" }, "organizer", facts),
    ).toBe(false);
    expect(
      canAccessResource({ id: "a", rol: "USUARIO" }, "moderator", facts),
    ).toBe(false);
    expect(
      canAccessResource({ id: "a", rol: "ADMIN" }, "moderator", {
        ...facts,
        moderationAllowed: false,
      }),
    ).toBe(false);
    expect(
      canAccessResource({ id: "m", rol: "MODERADOR" }, "moderator", facts),
    ).toBe(true);
  });

  it("rechaza token de formato incorrecto y origen HTTP productivo", () => {
    expect(validSession("a".repeat(64))).toBe(true);
    expect(validSession("short")).toBe(false);
    expect(() =>
      validateEnvironment({
        NODE_ENV: "production",
        DATABASE_RUNTIME_URL:
          "postgresql://comunidad_deportiva_app:fixture@localhost:5432/salepichanga_db",
        DATABASE_AUTH_URL:
          "postgresql://salepichanga_auth_gateway:fixture@localhost:5432/salepichanga_db",
        AUTH_ORIGIN: "http://localhost:4200",
        AUTH_CSRF_KEY: "c".repeat(64),
      }),
    ).toThrow("Y02");
  });

  it("liga CSRF al origen, la sesión y la vigencia", () => {
    const origin = "https://app.example.org";
    const guard = new CsrfGuard(
      new ConfigService({
        AUTH_ORIGIN: origin,
        AUTH_CSRF_KEY: "c".repeat(64),
        AUTH_COOKIE_SECURE: true,
      }),
    );
    const cookie = "a".repeat(64);
    const token = guard.issue(cookie);
    const context = (host: string, session: string, header: string) =>
      ({
        switchToHttp: () => ({
          getRequest: () => ({
            cookies: { sp_session: session, "XSRF-TOKEN": token },
            get: (key: string) => (key === "origin" ? host : header),
          }),
        }),
      }) as ExecutionContext;
    expect(guard.canActivate(context(origin, cookie, token))).toBe(true);
    expect(guard.options("/api/v1", true)).toMatchObject({
      secure: true,
      httpOnly: true,
      sameSite: "lax",
    });
    expect(() =>
      guard.canActivate(context(origin, "b".repeat(64), token)),
    ).toThrow(ForbiddenException);
    expect(() =>
      guard.canActivate(context("https://other.example.org", cookie, token)),
    ).toThrow(ForbiddenException);
    expect(() => guard.canActivate(context(origin, cookie, ""))).toThrow(
      ForbiddenException,
    );
    const clock = jest.spyOn(Date, "now").mockReturnValue(Date.now() + 901000);
    try {
      expect(() => guard.canActivate(context(origin, cookie, token))).toThrow(
        ForbiddenException,
      );
    } finally {
      clock.mockRestore();
    }
  });
});
