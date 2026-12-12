import {
  Body,
  Controller,
  Get,
  HttpCode,
  Param,
  ParseUUIDPipe,
  Patch,
  Post,
  Query,
  Req,
  UseGuards,
} from "@nestjs/common";
import { ApiCookieAuth, ApiHeader, ApiTags } from "@nestjs/swagger";
import type { Request } from "express";
import { CsrfGuard } from "../auth/csrf.guard";
import { SessionGuard } from "../sessions/session.guard";
import { sessionCookie } from "../sessions/session.service";
import {
  CancelEncounterDto,
  CreateEncounterDto,
  EditEncounterDto,
  EncounterFilterDto,
  PageDto,
  PlaceFilterDto,
  ScheduleDto,
} from "./encounters.dto";
import { EncountersService } from "./encounters.service";

const token = (request: Request) => request.cookies[sessionCookie] as string;

@ApiTags("Catálogos")
@Controller("catalogos")
export class CatalogsController {
  constructor(private readonly service: EncountersService) {}

  @Get("actividades")
  activities(@Query() query: PageDto) {
    return this.service.catalog("actividades", query.offset ?? 0);
  }

  @Get("comunas")
  municipalities(@Query() query: PageDto) {
    return this.service.catalog("comunas", query.offset ?? 0);
  }

  @Get("lugares")
  places(@Query() query: PlaceFilterDto) {
    return this.service.catalog("lugares", query.offset ?? 0, query.comuna);
  }
}

@ApiTags("Encuentros")
@Controller("encuentros")
export class EncountersController {
  constructor(private readonly service: EncountersService) {}

  @Get()
  browse(@Query() query: EncounterFilterDto) {
    return this.service.browse(query);
  }

  @Get("mis")
  @ApiCookieAuth(sessionCookie)
  @UseGuards(SessionGuard)
  mine(@Req() request: Request, @Query() query: PageDto) {
    return this.service.mine(token(request), query.offset ?? 0);
  }

  @Get(":id")
  detail(@Param("id", ParseUUIDPipe) id: string) {
    return this.service.detail(id);
  }
}

@ApiTags("Organizar")
@ApiCookieAuth(sessionCookie)
@ApiHeader({ name: "X-XSRF-TOKEN", required: true })
@UseGuards(CsrfGuard, SessionGuard)
@Controller("encuentros")
export class OrganizationController {
  constructor(private readonly service: EncountersService) {}

  @Post()
  create(@Req() request: Request, @Body() input: CreateEncounterDto) {
    return this.service.command(token(request), "crear", null, input);
  }

  @Patch(":id")
  edit(
    @Req() request: Request,
    @Param("id", ParseUUIDPipe) id: string,
    @Body() input: EditEncounterDto,
  ) {
    return this.service.command(token(request), "editar", id, input);
  }

  @Post(":id/duplicar")
  duplicate(
    @Req() request: Request,
    @Param("id", ParseUUIDPipe) id: string,
    @Body() input: ScheduleDto,
  ) {
    return this.service.command(token(request), "duplicar", id, input);
  }

  @Post(":id/publicar")
  @HttpCode(200)
  publish(@Req() request: Request, @Param("id", ParseUUIDPipe) id: string) {
    return this.service.command(token(request), "publicar", id);
  }

  @Post(":id/cerrar")
  @HttpCode(200)
  close(@Req() request: Request, @Param("id", ParseUUIDPipe) id: string) {
    return this.service.command(token(request), "cerrar", id);
  }

  @Post(":id/cancelar")
  @HttpCode(200)
  cancel(
    @Req() request: Request,
    @Param("id", ParseUUIDPipe) id: string,
    @Body() input: CancelEncounterDto,
  ) {
    return this.service.command(token(request), "cancelar", id, input);
  }

  @Post(":id/finalizar")
  @HttpCode(200)
  finish(@Req() request: Request, @Param("id", ParseUUIDPipe) id: string) {
    return this.service.command(token(request), "finalizar", id);
  }

  @Post(":id/invitacion")
  @HttpCode(200)
  invite(@Req() request: Request, @Param("id", ParseUUIDPipe) id: string) {
    return this.service.command(token(request), "invitar", id);
  }
}
