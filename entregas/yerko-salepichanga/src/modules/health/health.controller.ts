import { Controller, Get, ServiceUnavailableException } from "@nestjs/common";
import {
  ApiOkResponse,
  ApiServiceUnavailableResponse,
  ApiTags,
} from "@nestjs/swagger";
import { PrismaService } from "../../database/prisma.service";

@ApiTags("Salud")
@Controller("health")
export class HealthController {
  constructor(private readonly database: PrismaService) {}

  @Get()
  @ApiOkResponse({ schema: { example: { status: "ok" } } })
  @ApiServiceUnavailableResponse({
    description: "PostgreSQL no está disponible",
  })
  async check() {
    try {
      await this.database.checkConnection();
      return { status: "ok" };
    } catch {
      throw new ServiceUnavailableException();
    }
  }
}
