import { Injectable } from "@nestjs/common";
import { Prisma } from "../../database/generated/client";
import { SessionService } from "../sessions/session.service";
import { registrationError } from "../registrations/registrations.service";
import { IncidentDto } from "./incidents.dto";
@Injectable()
export class IncidentsService {
  constructor(private readonly sessions: SessionService) {}
  async command(
    token: string,
    operation: string,
    id: string,
    input: IncidentDto | { descripcion: string },
  ) {
    try {
      const [row] = await this.sessions.query<{
        item: unknown;
      }>(Prisma.sql`SELECT sp_enc.incident_command(
    ${token}::text,${operation}::text,${id}::uuid,${"jugador_id" in input ? input.jugador_id : null}::uuid,
    ${"categoria" in input ? input.categoria : null}::text,${input.descripcion}::text) AS item`);
      return row.item;
    } catch (error) {
      registrationError(error);
    }
  }
  async forMatch(token: string, encounter: string, offset: number) {
    try {
      const rows = await this.sessions.query<{ item: unknown }>(
        Prisma.sql`SELECT sp_enc.incident_for_match(${token}::text,${encounter}::uuid,${offset}::int) AS item`,
      );
      return rows.map((row) => row.item);
    } catch (error) {
      registrationError(error);
    }
  }
  async history(token: string, registration: string | null, offset: number) {
    try {
      const rows = await this.sessions.query<{ item: unknown }>(
        Prisma.sql`SELECT sp_enc.incident_history(${token}::text,${registration}::uuid,${offset}::int) AS item`,
      );
      return rows.map((row) => row.item);
    } catch (error) {
      registrationError(error);
    }
  }
}
