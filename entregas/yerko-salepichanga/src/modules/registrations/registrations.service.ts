import {
  BadRequestException,
  ConflictException,
  ForbiddenException,
  Injectable,
  NotFoundException,
  ServiceUnavailableException,
  UnauthorizedException,
} from "@nestjs/common";
import { setTimeout as pause } from "node:timers/promises";
import { sqlState } from "../../common/postgres-state";
import { Prisma } from "../../database/generated/client";
import { SessionService } from "../sessions/session.service";
import { RegistrationFilterDto, RegistrationState } from "./registrations.dto";

export interface Registration {
  id: string;
  encuentro_id: string;
  estado: RegistrationState;
  estado_persistido: RegistrationState;
  postulada_en: string;
  confirmada_en: string | null;
  resuelta_en: string | null;
  baja: {
    cancelada_en: string;
    anticipacion_segundos: number;
    mismo_dia: boolean;
    ultimo_momento: boolean;
  } | null;
}

export interface ResolvedAttendanceSummary {
  estado: "SIN_HISTORIAL" | "CON_HISTORIAL";
  presentes: number;
  ausentes: number;
  bajas: number;
  bajas_ultimas_4_horas: number;
  bajas_mismo_dia: number;
}

export interface OrganizerRegistration extends Registration {
  nombre_publico: string;
  mensaje: string | null;
  historial_asistencia: ResolvedAttendanceSummary;
  incidentes_reportados: number;
}

export interface PersonalRegistration extends Registration {
  encuentro: {
    id: string;
    titulo: string;
    actividad: string;
    lugar: string;
    comuna: string;
    inicio_en: string;
    termino_en: string;
    estado: string;
  };
  acciones: ("retirar" | "dar-de-baja")[];
}

type Transition = "aceptar" | "rechazar" | "retirar" | "dar-de-baja";
const transient = new Set(["40001", "40P01", "55P03"]);

export function registrationError(error: unknown): never {
  switch (sqlState(error)) {
    case "28000":
      throw new UnauthorizedException();
    case "42501":
      throw new ForbiddenException();
    case "P0002":
      throw new NotFoundException();
    case "22023":
    case "22001":
      throw new BadRequestException();
    case "23514":
    case "23505":
    case "P0001":
    case "40001":
    case "40P01":
    case "55P03":
      throw new ConflictException();
    case "3F000":
    case "42883":
      throw new ServiceUnavailableException();
    default:
      throw error;
  }
}

@Injectable()
export class RegistrationsService {
  constructor(private readonly sessions: SessionService) {}

  apply(token: string, encounter: string, message?: string) {
    return this.command<Registration & { creada: boolean }>(
      token,
      "postular",
      encounter,
      message,
    );
  }

  transition(token: string, action: Transition, id: string) {
    return this.command<Registration>(token, action, id);
  }

  forOrganizer(
    token: string,
    encounter: string,
    filters: RegistrationFilterDto,
  ) {
    return this.list<OrganizerRegistration>(token, encounter, filters);
  }

  personal(token: string, filters: RegistrationFilterDto) {
    return this.list<PersonalRegistration>(token, null, filters);
  }

  private async command<T>(
    token: string,
    action: Transition | "postular",
    id: string,
    message?: string,
  ): Promise<T> {
    const sql = Prisma.sql`SELECT sp_enc.registration_command(
      ${token}::text,${action}::text,${id}::uuid,${message ?? null}::text) AS item`;
    for (const delay of [20, 0]) {
      try {
        const [row] = await this.sessions.query<{ item: T }>(sql);
        return row.item;
      } catch (error) {
        const state = sqlState(error);
        if (!delay || !state || !transient.has(state)) registrationError(error);
        await pause(delay);
      }
    }
    throw new ServiceUnavailableException();
  }

  private async list<T>(
    token: string,
    encounter: string | null,
    filters: RegistrationFilterDto,
  ): Promise<T[]> {
    try {
      const rows = await this.sessions.query<{
        item: T;
      }>(Prisma.sql`SELECT sp_enc.registration_list(
        ${token}::text,${encounter}::uuid,${filters.estado ?? null}::text,${filters.offset ?? 0}::int) AS item`);
      return rows.map((row) => row.item);
    } catch (error) {
      registrationError(error);
    }
  }
}
