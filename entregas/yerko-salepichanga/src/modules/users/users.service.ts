import {
  BadRequestException,
  Injectable,
  NotFoundException,
  UnauthorizedException,
} from "@nestjs/common";
import { Prisma } from "../../database/generated/client";
import { Profile, SessionService } from "../sessions/session.service";
import { PublicProfileDto, UpdateProfileDto } from "./users.dto";

@Injectable()
export class UsersService {
  constructor(private readonly sessions: SessionService) {}

  async update(token: string, input: UpdateProfileDto) {
    if (Object.values(input).every((value) => value === undefined))
      throw new BadRequestException();
    const [profile] = await this.sessions.query<Profile>(Prisma.sql`
      SELECT * FROM sp_auth.update_profile(${token}::text,${input.nombres ?? null}::text,
        ${input.apellidos ?? null}::text,${input.nombre_publico ?? null}::text,
        ${input.telefono ?? null}::text,${input.telefono !== undefined}::boolean)
    `);
    if (!profile) throw new UnauthorizedException();
    return profile;
  }

  async publicName(id: string): Promise<PublicProfileDto> {
    const [profile] = await this.sessions.query<{
      nombre_publico: string | null;
    }>(Prisma.sql`
      SELECT sp_auth.public_name(${id}::uuid) AS nombre_publico
    `);
    if (!profile.nombre_publico) throw new NotFoundException();
    return { nombre_publico: profile.nombre_publico };
  }
}
