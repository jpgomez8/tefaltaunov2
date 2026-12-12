import {
  CanActivate,
  createParamDecorator,
  ExecutionContext,
  Injectable,
} from "@nestjs/common";
import type { Request } from "express";
import { Profile, SessionService, sessionCookie } from "./session.service";

export type SessionRequest = Request & { profile?: Profile };
export const CurrentProfile = createParamDecorator(
  (_data: unknown, context: ExecutionContext) =>
    context.switchToHttp().getRequest<SessionRequest>().profile,
);

@Injectable()
export class SessionGuard implements CanActivate {
  constructor(private readonly sessions: SessionService) {}
  async canActivate(context: ExecutionContext) {
    const request = context.switchToHttp().getRequest<SessionRequest>();
    request.profile = await this.sessions.get(request.cookies?.[sessionCookie]);
    return true;
  }
}
