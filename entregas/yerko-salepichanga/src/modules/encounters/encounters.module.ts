import { Module } from "@nestjs/common";
import { PrismaModule } from "../../database/prisma.module";
import { AuthModule } from "../auth/auth.module";
import { SessionsModule } from "../sessions/sessions.module";
import {
  CatalogsController,
  EncountersController,
  OrganizationController,
} from "./encounters.controller";
import { EncountersService } from "./encounters.service";

@Module({
  imports: [PrismaModule, AuthModule, SessionsModule],
  controllers: [
    CatalogsController,
    EncountersController,
    OrganizationController,
  ],
  providers: [EncountersService],
})
export class EncountersModule {}
