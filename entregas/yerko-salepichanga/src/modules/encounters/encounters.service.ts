import {
  BadRequestException,
  ConflictException,
  ForbiddenException,
  Injectable,
  NotFoundException,
  ServiceUnavailableException,
  UnauthorizedException,
} from "@nestjs/common";
import { sqlState } from "../../common/postgres-state";
import { Prisma } from "../../database/generated/client";
import { PrismaService } from "../../database/prisma.service";
import { SessionService } from "../sessions/session.service";
import { EncounterFilterDto } from "./encounters.dto";

type Action =
  | "crear"
  | "editar"
  | "duplicar"
  | "publicar"
  | "cerrar"
  | "cancelar"
  | "finalizar"
  | "invitar";
type Item = Record<string, unknown>;

export function validateWindow(start?: string, end?: string) {
  if (start && end && Date.parse(start) >= Date.parse(end))
    throw new BadRequestException();
}

@Injectable()
export class EncountersService {
  constructor(
    private readonly database: PrismaService,
    private readonly sessions: SessionService,
  ) {}

  private async withErrors<T>(operation: () => Promise<T>) {
    try {
      return await operation();
    } catch (error) {
      switch (sqlState(error)) {
        case "28000":
          throw new UnauthorizedException();
        case "42501":
          throw new ForbiddenException();
        case "P0002":
          throw new NotFoundException();
        case "22023":
        case "23502":
        case "23503":
        case "22001":
        case "22007":
          throw new BadRequestException();
        case "23514":
        case "P0001":
        case "55P03":
        case "40001":
        case "40P01":
          throw new ConflictException();
        case "3F000":
        case "42883":
          throw new ServiceUnavailableException();
        default:
          throw error;
      }
    }
  }

  async catalog(
    kind: "actividades" | "comunas" | "lugares",
    offset: number,
    municipality?: string,
  ) {
    return this.withErrors(async () =>
      (
        await this.database.read<{ item: Item }>(Prisma.sql`
      SELECT sp_enc.catalog(${kind}::text,${municipality ?? null}::uuid,${offset}::int) AS item
    `)
      ).map((row) => row.item),
    );
  }

  async browse(query: EncounterFilterDto) {
    validateWindow(query.desde, query.hasta);
    return this.withErrors(async () =>
      (
        await this.database.read<{ item: Item }>(Prisma.sql`
      SELECT sp_enc.browse(${query.comuna ?? null}::uuid,${query.actividad ?? null}::uuid,
        ${query.desde ?? null}::timestamptz,${query.hasta ?? null}::timestamptz,${query.offset ?? 0}::int) AS item
    `)
      ).map((row) => row.item),
    );
  }

  async detail(id: string) {
    const [row] = await this.withErrors(() =>
      this.database.read<{ item: Item | null }>(Prisma.sql`
      SELECT sp_enc.detail(${id}::uuid) AS item
    `),
    );
    if (!row.item) throw new NotFoundException();
    return row.item;
  }

  async mine(token: string, offset: number) {
    return this.withErrors(async () =>
      (
        await this.sessions.query<{ item: Item }>(Prisma.sql`
      SELECT sp_enc.mine(${token}::text,${offset}::int) AS item
    `)
      ).map((row) => row.item),
    );
  }

  async command(
    token: string,
    action: Action,
    id: string | null,
    input: object = {},
  ) {
    if (
      action === "editar" &&
      Object.values(input).every((value) => value === undefined)
    )
      throw new BadRequestException();
    const [row] = await this.withErrors(() =>
      this.sessions.query<{ item: Item }>(Prisma.sql`
      SELECT sp_enc.command(${token}::text,${action}::text,${id}::uuid,${JSON.stringify(input)}::jsonb) AS item
    `),
    );
    return row.item;
  }
}
