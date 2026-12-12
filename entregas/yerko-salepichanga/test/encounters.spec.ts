import { BadRequestException } from "@nestjs/common";
import { plainToInstance } from "class-transformer";
import { validate } from "class-validator";
import {
  ScheduleDto,
  CreateEncounterDto,
} from "../src/modules/encounters/encounters.dto";
import { validateWindow } from "../src/modules/encounters/encounters.service";

describe("Y03 validación", () => {
  it("acepta timestamps explícitos y rechaza fecha sin zona", async () => {
    const dto = plainToInstance(ScheduleDto, {
      inicio_en: "2090-12-10T19:00:00-03:00",
      termino_en: "2090-12-10T23:00:00Z",
    });
    expect(await validate(dto)).toHaveLength(0);
    dto.inicio_en = "2090-12-10T19:00:00";
    expect((await validate(dto)).map((e) => e.property)).toContain("inicio_en");
  });
  it("rechaza intervalos vacíos y conserva instantes equivalentes", () => {
    expect(() =>
      validateWindow("2090-12-10T19:00:00-03:00", "2090-12-10T22:00:00Z"),
    ).toThrow(BadRequestException);
    expect(() =>
      validateWindow("2090-12-10T19:00:00-03:00", "2090-12-10T23:00:00Z"),
    ).not.toThrow();
  });
  it("rechaza cupos cero, precios negativos y actor cliente", async () => {
    const dto = plainToInstance(CreateEncounterDto, {
      vacantes_ofertadas: 0,
      aporte_clp: -1,
      organizador_id: "x",
    });
    expect(
      (
        await validate(dto, { whitelist: true, forbidNonWhitelisted: true })
      ).map((e) => e.property),
    ).toEqual(
      expect.arrayContaining([
        "vacantes_ofertadas",
        "aporte_clp",
        "organizador_id",
      ]),
    );
  });
});
