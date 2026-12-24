import {
  Body,
  Controller,
  Get,
  Param,
  ParseUUIDPipe,
  Post,
  Query,
  Req,
  UseGuards,
  HttpCode,
} from "@nestjs/common";
import { ApiCookieAuth, ApiHeader, ApiTags } from "@nestjs/swagger";
import type { Request } from "express";
import { CsrfGuard } from "../auth/csrf.guard";
import { PageDto } from "../encounters/encounters.dto";
import { SessionGuard } from "../sessions/session.guard";
import { sessionCookie } from "../sessions/session.service";
import { IncidentDto, ReplyDto } from "./incidents.dto";
import { IncidentsService } from "./incidents.service";
@ApiTags("Incidentes")
@ApiCookieAuth(sessionCookie)
@Controller()
export class IncidentsController {
  constructor(private readonly incidents: IncidentsService) {}
  @Post("encuentros/:id/reportes")
  @UseGuards(CsrfGuard, SessionGuard)
  @ApiHeader({ name: "X-XSRF-TOKEN", required: true })
  create(
    @Req() req: Request,
    @Param("id", ParseUUIDPipe) id: string,
    @Body() input: IncidentDto,
  ) {
    return this.incidents.command(
      req.cookies[sessionCookie] as string,
      "crear",
      id,
      input,
    );
  }
  @Post("reportes/:id/replica")
  @HttpCode(200)
  @UseGuards(CsrfGuard, SessionGuard)
  @ApiHeader({ name: "X-XSRF-TOKEN", required: true })
  reply(
    @Req() req: Request,
    @Param("id", ParseUUIDPipe) id: string,
    @Body() input: ReplyDto,
  ) {
    return this.incidents.command(
      req.cookies[sessionCookie] as string,
      "replicar",
      id,
      input,
    );
  }
  @Get("encuentros/:id/reportes")
  @UseGuards(SessionGuard)
  forMatch(
    @Req() req: Request,
    @Param("id", ParseUUIDPipe) id: string,
    @Query() page: PageDto,
  ) {
    return this.incidents.forMatch(
      req.cookies[sessionCookie] as string,
      id,
      page.offset ?? 0,
    );
  }
  @Get("mis-incidentes")
  @UseGuards(SessionGuard)
  mine(@Req() req: Request, @Query() page: PageDto) {
    return this.incidents.history(
      req.cookies[sessionCookie] as string,
      null,
      page.offset ?? 0,
    );
  }
  @Get("postulaciones/:id/incidentes")
  @UseGuards(SessionGuard)
  history(
    @Req() req: Request,
    @Param("id", ParseUUIDPipe) id: string,
    @Query() page: PageDto,
  ) {
    return this.incidents.history(
      req.cookies[sessionCookie] as string,
      id,
      page.offset ?? 0,
    );
  }
}
