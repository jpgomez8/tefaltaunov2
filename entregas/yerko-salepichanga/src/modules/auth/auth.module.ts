import { Module } from "@nestjs/common";
import { SessionsModule } from "../sessions/sessions.module";
import { AuthController } from "./auth.controller";
import { AuthService } from "./auth.service";
import { CsrfGuard } from "./csrf.guard";

@Module({
  imports: [SessionsModule],
  controllers: [AuthController],
  providers: [AuthService, CsrfGuard],
  exports: [CsrfGuard],
})
export class AuthModule {}
