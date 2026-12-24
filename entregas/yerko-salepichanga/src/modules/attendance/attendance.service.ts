import { Injectable } from "@nestjs/common";
import { setTimeout as pause } from "node:timers/promises";
import { sqlState } from "../../common/postgres-state";
import { Prisma } from "../../database/generated/client";
import {
  registrationError,
  ResolvedAttendanceSummary,
} from "../registrations/registrations.service";
import { SessionService } from "../sessions/session.service";
import { AttendanceDto } from "./attendance.dto";

export interface Attendance {
  inscripcion_id: string;
  encuentro_id: string;
  estado: "SIN_VERIFICAR" | "PRESENTE" | "AUSENTE" | "EN_REVISION";
  registrada_en: string | null;
}

@Injectable()
export class AttendanceService {
  constructor(private readonly sessions: SessionService) {}

  async record(
    token: string,
    id: string,
    input: AttendanceDto,
  ): Promise<Attendance> {
    for (const delay of [20, 0]) {
      try {
        const [row] = await this.sessions.query<{
          item: Attendance;
        }>(Prisma.sql`
          SELECT sp_enc.attendance_record(${token}::text,${id}::uuid,${input.estado}::text) AS item`);
        return row.item;
      } catch (error) {
        if (
          !delay ||
          !["40001", "40P01", "55P03"].includes(sqlState(error) ?? "")
        )
          registrationError(error);
        await pause(delay);
      }
    }
    throw new Error("No se completó el registro de asistencia");
  }

  async list(
    token: string,
    encounter: string | null,
    offset: number,
  ): Promise<Attendance[]> {
    try {
      const rows = await this.sessions.query<{ item: Attendance }>(Prisma.sql`
        SELECT sp_enc.attendance_list(${token}::text,${encounter}::uuid,${offset}::int) AS item`);
      return rows.map((row) => row.item);
    } catch (error) {
      registrationError(error);
    }
  }

  async summary(token: string): Promise<ResolvedAttendanceSummary> {
    try {
      const [row] = await this.sessions.query<{
        item: ResolvedAttendanceSummary;
      }>(Prisma.sql`
        SELECT sp_enc.my_attendance_summary(${token}::text) AS item`);
      return row.item;
    } catch (error) {
      registrationError(error);
    }
  }
}
