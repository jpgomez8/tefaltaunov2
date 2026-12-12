import {
  Body,
  Controller,
  Get,
  Param,
  ParseUUIDPipe,
  Patch,
  Req,
  UseGuards,
} from "@nestjs/common";
import { ApiCookieAuth, ApiHeader, ApiTags } from "@nestjs/swagger";
import type { Request } from "express";
import { CsrfGuard } from "../auth/csrf.guard";
import { CurrentProfile, SessionGuard } from "../sessions/session.guard";
import { Profile, sessionCookie } from "../sessions/session.service";
import { UpdateProfileDto } from "./users.dto";
import { UsersService } from "./users.service";

@ApiTags("Usuarios")
@ApiCookieAuth(sessionCookie)
@Controller("usuarios")
export class UsersController {
  constructor(private readonly users: UsersService) {}

  @Get("me")
  @UseGuards(SessionGuard)
  me(@CurrentProfile() profile: Profile) {
    return profile;
  }

  @Patch("me")
  @UseGuards(CsrfGuard, SessionGuard)
  @ApiHeader({ name: "X-XSRF-TOKEN", required: true })
  update(@Req() req: Request, @Body() input: UpdateProfileDto) {
    return this.users.update(req.cookies[sessionCookie] as string, input);
  }

  @Get(":id/nombre-publico")
  @UseGuards(SessionGuard)
  publicName(@Param("id", new ParseUUIDPipe()) id: string) {
    return this.users.publicName(id);
  }
}
