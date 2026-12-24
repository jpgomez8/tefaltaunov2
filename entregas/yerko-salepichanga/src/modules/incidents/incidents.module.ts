import { Module } from "@nestjs/common";
import { AuthModule } from "../auth/auth.module";
import { SessionsModule } from "../sessions/sessions.module";
import { IncidentsController } from "./incidents.controller";
import { IncidentsService } from "./incidents.service";
@Module({
  imports: [AuthModule, SessionsModule],
  controllers: [IncidentsController],
  providers: [IncidentsService],
})
export class IncidentsModule {}
