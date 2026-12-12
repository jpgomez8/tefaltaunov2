import {
  Injectable,
  ServiceUnavailableException,
  UnauthorizedException,
  OnApplicationShutdown,
} from "@nestjs/common";
import { ConfigService } from "@nestjs/config";
import { PrismaPg } from "@prisma/adapter-pg";
import { randomBytes } from "node:crypto";
import { Prisma, PrismaClient } from "../../database/generated/client";

export interface Profile {
  id: string;
  nombres: string;
  apellidos: string;
  nombre_publico: string;
  email: string;
  telefono: string | null;
  rol: "USUARIO" | "MODERADOR" | "ADMIN";
  email_verificado: boolean;
}

export const sessionCookie = "sp_session";
export const validSession = (token: unknown): token is string =>
  typeof token === "string" && /^[a-f0-9]{64}$/.test(token);

@Injectable()
export class SessionService implements OnApplicationShutdown {
  private readonly client?: PrismaClient;
  constructor(config: ConfigService) {
    const url = config.get<string>("DATABASE_AUTH_URL");
    if (url)
      this.client = new PrismaClient({
        adapter: new PrismaPg({
          connectionString: url,
          max: 5,
          connectionTimeoutMillis: 3000,
          query_timeout: 4000,
          statement_timeout: 3500,
        }),
      });
  }

  async query<T>(sql: Prisma.Sql): Promise<T[]> {
    if (!this.client) throw new ServiceUnavailableException();
    return this.client.$queryRaw<T[]>(sql);
  }

  async get(token: unknown): Promise<Profile> {
    if (!validSession(token)) throw new UnauthorizedException();
    const [profile] = await this.query<Profile>(
      Prisma.sql`SELECT * FROM sp_auth.profile(${token}::text)`,
    );
    if (!profile) throw new UnauthorizedException();
    return profile;
  }

  async issue(email: string, proof: string, previous: unknown) {
    const token = randomBytes(32).toString("hex");
    const [row] = await this.query<{ expires: Date | null }>(Prisma.sql`
      SELECT sp_auth.issue(${email}::text,${proof}::text,${token}::text,
        ${validSession(previous) ? previous : null}::text) AS expires
    `);
    if (!row.expires) throw new UnauthorizedException();
    return { token, expires: row.expires };
  }

  async revoke(token: string) {
    await this.query(Prisma.sql`SELECT sp_auth.revoke(${token}::text)`);
  }

  async onApplicationShutdown() {
    await this.client?.$disconnect();
  }
}
