import { Injectable, OnApplicationShutdown } from "@nestjs/common";
import { ConfigService } from "@nestjs/config";
import { PrismaPg } from "@prisma/adapter-pg";
import { Prisma, PrismaClient } from "./generated/client";

@Injectable()
export class PrismaService implements OnApplicationShutdown {
  private readonly client: PrismaClient;

  constructor(config: ConfigService) {
    const adapter = new PrismaPg({
      connectionString: config.getOrThrow<string>("DATABASE_RUNTIME_URL"),
      connectionTimeoutMillis: 3000,
      query_timeout: 3000,
      statement_timeout: 3000,
      options: "-c default_transaction_read_only=on",
      max: 5,
    });
    this.client = new PrismaClient({ adapter });
  }

  read<T>(sql: Prisma.Sql): Promise<T[]> {
    return this.client.$queryRaw<T[]>(sql);
  }

  async checkConnection(): Promise<void> {
    await this.client.$queryRaw`SELECT 1`;
  }

  async consultarCuposPublicados(encuentroId: string): Promise<number | null> {
    const [row] = await this.client.$queryRaw<{ cupos: number | null }[]>`
      SELECT public.consultar_cupos_publicados(${encuentroId}::uuid) AS cupos
    `;
    return row.cupos;
  }

  async onApplicationShutdown(): Promise<void> {
    await this.client.$disconnect();
  }
}
