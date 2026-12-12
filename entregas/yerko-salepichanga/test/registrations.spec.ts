import { ConflictException, ForbiddenException } from "@nestjs/common";
import { plainToInstance } from "class-transformer";
import { validate } from "class-validator";
import { Prisma } from "../src/database/generated/client";
import {
  ApplyDto,
  RegistrationFilterDto,
} from "../src/modules/registrations/registrations.dto";
import {
  RegistrationsService,
  registrationError,
} from "../src/modules/registrations/registrations.service";
import { SessionService } from "../src/modules/sessions/session.service";

const sqlError = (code: string) =>
  new Prisma.PrismaClientKnownRequestError("fixture", {
    code: "P2010",
    clientVersion: "7",
    meta: { code },
  });

describe("Y04 DTO y errores", () => {
  it("rechaza estado, actor y mensaje demasiado largo", async () => {
    const input = plainToInstance(ApplyDto, {
      mensaje: "a".repeat(501),
      usuario_id: "fixture",
      estado: "CONFIRMADA",
    });
    expect(
      (
        await validate(input, { whitelist: true, forbidNonWhitelisted: true })
      ).map((e) => e.property),
    ).toEqual(expect.arrayContaining(["mensaje", "estado", "usuario_id"]));
  });
  it("acepta estados definidos y limita paginación", async () => {
    expect(
      await validate(
        plainToInstance(RegistrationFilterDto, {
          estado: "VENCIDA",
          offset: "50",
        }),
      ),
    ).toEqual([]);
    const invalid = plainToInstance(RegistrationFilterDto, {
      estado: "OTRO",
      offset: "5001",
    });
    expect((await validate(invalid)).map((e) => e.property)).toEqual(
      expect.arrayContaining(["estado", "offset"]),
    );
  });
  it("traduce conflictos y denegaciones de autorización", () => {
    expect(() => registrationError(sqlError("42501"))).toThrow(
      ForbiddenException,
    );
    expect(() => registrationError(sqlError("23514"))).toThrow(
      ConflictException,
    );
  });
  it.each(["55P03", "40001", "40P01"])(
    "reintenta una vez SQLSTATE %s",
    async (code) => {
      const item = { id: "fixture", creada: true };
      const query = jest
        .fn()
        .mockRejectedValueOnce(sqlError(code))
        .mockResolvedValueOnce([{ item }]);
      const service = new RegistrationsService({
        query,
      } as unknown as SessionService);
      await expect(service.apply("fixture", "fixture")).resolves.toEqual(item);
      expect(query).toHaveBeenCalledTimes(2);
    },
  );
  it("no reintenta conflictos de estado y limita fallos transitorios consecutivos", async () => {
    const query = jest.fn().mockRejectedValueOnce(sqlError("23514"));
    const service = new RegistrationsService({
      query,
    } as unknown as SessionService);
    await expect(
      service.transition("fixture", "aceptar", "fixture"),
    ).rejects.toBeInstanceOf(ConflictException);
    expect(query).toHaveBeenCalledTimes(1);
    query.mockClear().mockRejectedValue(sqlError("55P03"));
    await expect(
      service.transition("fixture", "aceptar", "fixture"),
    ).rejects.toBeInstanceOf(ConflictException);
    expect(query).toHaveBeenCalledTimes(2);
  });
});
