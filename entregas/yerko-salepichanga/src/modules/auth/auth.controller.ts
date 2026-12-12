import {
  Body,
  Controller,
  Get,
  HttpCode,
  Post,
  Req,
  Res,
  UseGuards,
} from "@nestjs/common";
import {
  ApiCookieAuth,
  ApiHeader,
  ApiOperation,
  ApiTags,
} from "@nestjs/swagger";
import { Throttle } from "@nestjs/throttler";
import type { Request, Response } from "express";
import { SessionGuard } from "../sessions/session.guard";
import { SessionService, sessionCookie } from "../sessions/session.service";
import { LoginDto, RegisterDto } from "./auth.dto";
import { AuthService } from "./auth.service";
import { csrfCookie, CsrfGuard } from "./csrf.guard";

const sessionPath = "/api/v1";

@ApiTags("Autenticación")
@Controller("auth")
export class AuthController {
  constructor(
    private readonly auth: AuthService,
    private readonly csrf: CsrfGuard,
    private readonly sessions: SessionService,
  ) {}

  @Get("csrf")
  @ApiOperation({
    summary: "Obtener cookie CSRF para peticiones del mismo origen",
  })
  token(@Req() req: Request, @Res({ passthrough: true }) response: Response) {
    response.cookie(csrfCookie, this.csrf.issue(req.cookies?.[sessionCookie]), {
      ...this.csrf.options("/", false),
      maxAge: 900000,
    });
    return { status: "ok" };
  }

  @Post("registro")
  @Throttle({ default: { limit: 8, ttl: 60000 } })
  @UseGuards(CsrfGuard)
  @ApiHeader({ name: "X-XSRF-TOKEN", required: true })
  register(@Body() input: RegisterDto) {
    return this.auth.register(input);
  }

  @Post("login")
  @HttpCode(200)
  @Throttle({ default: { limit: 20, ttl: 60000 } })
  @UseGuards(CsrfGuard)
  @ApiHeader({ name: "X-XSRF-TOKEN", required: true })
  async login(
    @Body() input: LoginDto,
    @Req() req: Request,
    @Res({ passthrough: true }) response: Response,
  ) {
    const session = await this.auth.login(input, req.cookies?.[sessionCookie]);
    response.cookie(sessionCookie, session.token, {
      ...this.csrf.options(sessionPath, true),
      expires: session.expires,
    });
    response.clearCookie(csrfCookie, this.csrf.options("/", false));
    return { status: "ok", returnTo: session.returnTo };
  }

  @Post("logout")
  @HttpCode(204)
  @UseGuards(CsrfGuard, SessionGuard)
  @ApiCookieAuth(sessionCookie)
  @ApiHeader({ name: "X-XSRF-TOKEN", required: true })
  async logout(
    @Req() req: Request,
    @Res({ passthrough: true }) response: Response,
  ) {
    await this.sessions.revoke(req.cookies[sessionCookie] as string);
    response.clearCookie(sessionCookie, this.csrf.options(sessionPath, true));
    response.clearCookie(csrfCookie, this.csrf.options("/", false));
  }
}
