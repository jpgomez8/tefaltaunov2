import {
  CanActivate,
  ExecutionContext,
  ForbiddenException,
  Injectable,
  ServiceUnavailableException,
} from "@nestjs/common";
import { ConfigService } from "@nestjs/config";
import { createHmac, randomBytes, timingSafeEqual } from "node:crypto";
import type { CookieOptions, Request } from "express";
import { sessionCookie, validSession } from "../sessions/session.service";

export const csrfCookie = "XSRF-TOKEN";
const validitySeconds = 900;

@Injectable()
export class CsrfGuard implements CanActivate {
  constructor(private readonly config: ConfigService) {}

  private signature(value: string, session: unknown) {
    const key = this.config.get<string>("AUTH_CSRF_KEY");
    if (!key) throw new ServiceUnavailableException();
    return createHmac("sha256", Buffer.from(key, "hex"))
      .update(value)
      .update(".")
      .update(validSession(session) ? session : "anonymous")
      .digest("hex");
  }

  issue(session: unknown) {
    const value =
      Math.floor(Date.now() / 1000) + "." + randomBytes(32).toString("hex");
    return value + "." + this.signature(value, session);
  }

  options(path: string, httpOnly: boolean): CookieOptions {
    return {
      path,
      httpOnly,
      sameSite: "lax",
      secure: this.config.get("AUTH_COOKIE_SECURE") === true,
    };
  }

  canActivate(context: ExecutionContext) {
    const request = context.switchToHttp().getRequest<Request>();
    const allowed = this.config.get<string>("AUTH_ORIGIN");
    if (!allowed) throw new ServiceUnavailableException();
    if (request.get("origin") !== allowed) throw new ForbiddenException();

    const header = request.get("x-xsrf-token");
    const cookie: unknown = request.cookies?.[csrfCookie];
    if (
      !header ||
      header !== cookie ||
      !/^\d{10}\.[a-f0-9]{64}\.[a-f0-9]{64}$/.test(header)
    ) {
      throw new ForbiddenException();
    }
    const [timestamp, nonce, mac] = header.split(".");
    const age = Date.now() / 1000 - Number(timestamp);
    const expected = this.signature(
      timestamp + "." + nonce,
      request.cookies?.[sessionCookie],
    );
    if (
      age < -5 ||
      age >= validitySeconds ||
      !timingSafeEqual(Buffer.from(mac, "hex"), Buffer.from(expected, "hex"))
    )
      throw new ForbiddenException();
    return true;
  }
}
