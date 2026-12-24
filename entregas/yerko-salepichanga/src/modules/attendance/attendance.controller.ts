import {
  Body,
  Controller,
  Get,
  Param,
  ParseUUIDPipe,
  Put,
  Query,
  Req,
  UseGuards,
} from "@nestjs/common";
import { ApiCookieAuth, ApiHeader, ApiTags } from "@nestjs/swagger";
import type { Request } from "express";
import { CsrfGuard } from "../auth/csrf.guard";
import { PageDto } from "../encounters/encounters.dto";
import { SessionGuard } from "../sessions/session.guard";
import { sessionCookie } from "../sessions/session.service";
import { AttendanceDto } from "./attendance.dto";
import { AttendanceService } from "./attendance.service";

@ApiTags("Asistencias")
@ApiCookieAuth(sessionCookie)
@Controller()
export class AttendanceController {
  constructor(private readonly attendance: AttendanceService) {}

  @Put("postulaciones/:id/asistencia")
  @ApiHeader({ name: "X-XSRF-TOKEN", required: true })
  @UseGuards(CsrfGuard, SessionGuard)
  record(
    @Req() req: Request,
    @Param("id", ParseUUIDPipe) id: string,
    @Body() input: AttendanceDto,
  ) {
    return this.attendance.record(
      req.cookies[sessionCookie] as string,
      id,
      input,
    );
  }

  @Get("encuentros/:id/asistencias")
  @UseGuards(SessionGuard)
  list(
    @Req() req: Request,
    @Param("id", ParseUUIDPipe) id: string,
    @Query() page: PageDto,
  ) {
    return this.attendance.list(
      req.cookies[sessionCookie] as string,
      id,
      page.offset ?? 0,
    );
  }

  @Get("mis-asistencias")
  @UseGuards(SessionGuard)
  personal(@Req() req: Request, @Query() page: PageDto) {
    return this.attendance.list(
      req.cookies[sessionCookie] as string,
      null,
      page.offset ?? 0,
    );
  }

  @Get("mi-historial")
  @UseGuards(SessionGuard)
  summary(@Req() req: Request) {
    return this.attendance.summary(req.cookies[sessionCookie] as string);
  }
}
