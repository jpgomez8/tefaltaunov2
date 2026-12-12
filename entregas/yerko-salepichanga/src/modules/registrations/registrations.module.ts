import { Module } from "@nestjs/common";
import { AuthModule } from "../auth/auth.module";
import { SessionsModule } from "../sessions/sessions.module";
import {
  RegistrationTransitionsController,
  RegistrationsController,
} from "./registrations.controller";
import { RegistrationsService } from "./registrations.service";

@Module({
  imports: [AuthModule, SessionsModule],
  controllers: [RegistrationsController, RegistrationTransitionsController],
  providers: [RegistrationsService],
})
export class RegistrationsModule {}
