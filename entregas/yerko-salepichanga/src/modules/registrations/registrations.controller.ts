import {
  Body,
  Controller,
  Get,
  HttpCode,
  Param,
  ParseUUIDPipe,
  Post,
  Query,
  Req,
  Res,
  UseGuards,
} from "@nestjs/common";
import { ApiCookieAuth, ApiHeader, ApiTags } from "@nestjs/swagger";
import type { Request, Response } from "express";
import { CsrfGuard } from "../auth/csrf.guard";
import { SessionGuard } from "../sessions/session.guard";
import { sessionCookie } from "../sessions/session.service";
import { ApplyDto, RegistrationFilterDto } from "./registrations.dto";
import { RegistrationsService } from "./registrations.service";

const session = (req: Request) => req.cookies[sessionCookie] as string;

@ApiTags("Postulaciones")
@ApiCookieAuth(sessionCookie)
@Controller()
export class RegistrationsController {
  constructor(private readonly registrations: RegistrationsService) {}

  @Post("encuentros/:id/postulaciones")
  @ApiHeader({ name: "X-XSRF-TOKEN", required: true })
  @UseGuards(CsrfGuard, SessionGuard)
  async apply(
    @Req() req: Request,
    @Param("id", ParseUUIDPipe) id: string,
    @Body() input: ApplyDto,
    @Res({ passthrough: true }) response: Response,
  ) {
    const { creada, ...registration } = await this.registrations.apply(
      session(req),
      id,
      input.mensaje,
    );
    response.status(creada ? 201 : 200);
    return registration;
  }

  @Get("encuentros/:id/postulaciones")
  @UseGuards(SessionGuard)
  list(
    @Req() req: Request,
    @Param("id", ParseUUIDPipe) id: string,
    @Query() query: RegistrationFilterDto,
  ) {
    return this.registrations.forOrganizer(session(req), id, query);
  }

  @Get("mis-postulaciones")
  @UseGuards(SessionGuard)
  personal(@Req() req: Request, @Query() query: RegistrationFilterDto) {
    return this.registrations.personal(session(req), query);
  }
}

@ApiTags("Postulaciones")
@ApiCookieAuth(sessionCookie)
@ApiHeader({ name: "X-XSRF-TOKEN", required: true })
@UseGuards(CsrfGuard, SessionGuard)
@Controller("postulaciones")
export class RegistrationTransitionsController {
  constructor(private readonly registrations: RegistrationsService) {}

  @Post(":id/aceptar")
  @HttpCode(200)
  accept(@Req() req: Request, @Param("id", ParseUUIDPipe) id: string) {
    return this.registrations.transition(session(req), "aceptar", id);
  }

  @Post(":id/rechazar")
  @HttpCode(200)
  reject(@Req() req: Request, @Param("id", ParseUUIDPipe) id: string) {
    return this.registrations.transition(session(req), "rechazar", id);
  }

  @Post(":id/retirar")
  @HttpCode(200)
  withdraw(@Req() req: Request, @Param("id", ParseUUIDPipe) id: string) {
    return this.registrations.transition(session(req), "retirar", id);
  }

  @Post(":id/dar-de-baja")
  @HttpCode(200)
  drop(@Req() req: Request, @Param("id", ParseUUIDPipe) id: string) {
    return this.registrations.transition(session(req), "dar-de-baja", id);
  }
}
