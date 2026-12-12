import {
  CanActivate,
  ExecutionContext,
  ForbiddenException,
  Injectable,
  SetMetadata,
  Type,
} from "@nestjs/common";
import { ModuleRef, Reflector } from "@nestjs/core";
import { SessionRequest } from "../modules/sessions/session.guard";
import { Profile } from "../modules/sessions/session.service";

type Requirement = "organizer" | "participant" | "moderator";
interface ResourceFacts {
  organizerId: string;
  participantIds: readonly string[];
  moderationAllowed: boolean;
}
export interface ResourceFactsLoader {
  load(resourceId: string, viewerId: string): Promise<ResourceFacts | null>;
}
const metadata = "sp.resource.requirement";
export const RequireResource = (
  requirement: Requirement,
  loader: Type<ResourceFactsLoader>,
) => SetMetadata(metadata, { requirement, loader });

export function canAccessResource(
  profile: Pick<Profile, "id" | "rol">,
  requirement: Requirement,
  facts: ResourceFacts,
) {
  switch (requirement) {
    case "organizer":
      return facts.organizerId === profile.id;
    case "participant":
      return facts.participantIds.includes(profile.id);
    case "moderator":
      return (
        facts.moderationAllowed &&
        (profile.rol === "MODERADOR" || profile.rol === "ADMIN")
      );
  }
}

@Injectable()
export class ResourceAuthorizationGuard implements CanActivate {
  constructor(
    private readonly reflector: Reflector,
    private readonly modules: ModuleRef,
  ) {}
  async canActivate(context: ExecutionContext) {
    const request = context.switchToHttp().getRequest<SessionRequest>();
    const policy = this.reflector.get<{
      requirement: Requirement;
      loader: Type<ResourceFactsLoader>;
    }>(metadata, context.getHandler());
    const id = request.params.id;
    if (
      !policy ||
      !request.profile ||
      typeof id !== "string" ||
      !/^[a-f0-9]{8}-(?:[a-f0-9]{4}-){3}[a-f0-9]{12}$/i.test(id)
    )
      throw new ForbiddenException();
    const facts = await this.modules
      .get(policy.loader, { strict: false })
      .load(id, request.profile.id);
    if (
      !facts ||
      !canAccessResource(request.profile, policy.requirement, facts)
    )
      throw new ForbiddenException();
    return true;
  }
}
