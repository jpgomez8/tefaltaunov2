import {
  BadRequestException,
  ConflictException,
  Injectable,
  UnauthorizedException,
} from "@nestjs/common";
import { argon2id, hash, verify } from "argon2";
import { createHash, randomBytes } from "node:crypto";
import { Prisma } from "../../database/generated/client";
import { SessionService } from "../sessions/session.service";
import { LoginDto, RegisterDto } from "./auth.dto";

const argonOptions = {
  type: argon2id as typeof argon2id,
  memoryCost: 19456,
  timeCost: 2,
  parallelism: 1,
};
export const hashPassword = (password: string) => hash(password, argonOptions);
export const verifyPassword = async (verifier: string, password: string) => {
  try {
    return await verify(verifier, password);
  } catch {
    return false;
  }
};

export function safeReturn(value?: string) {
  if (value === undefined) return undefined;
  if (
    !/^\/encuentros\/[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$/i.test(value)
  ) {
    throw new BadRequestException();
  }
  return value;
}

@Injectable()
export class AuthService {
  private dummyVerifier?: Promise<string>;
  constructor(private readonly sessions: SessionService) {}

  async register(input: RegisterDto) {
    const verifier = await hashPassword(input.password);
    const [row] = await this.sessions.query<{ id: string | null }>(Prisma.sql`
      SELECT sp_auth.register(${input.nombres}::text,${input.apellidos}::text,
        ${input.nombre_publico}::text,${input.email}::text,${verifier}::text,${input.telefono ?? null}::text) AS id
    `);
    if (!row.id) throw new ConflictException();
    return { status: "registered" };
  }

  async login(input: LoginDto, previous: unknown) {
    const returnTo = safeReturn(input.returnTo);
    this.dummyVerifier ??= hashPassword(randomBytes(32).toString("hex"));
    const [row] = await this.sessions.query<{
      verifier: string | null;
    }>(Prisma.sql`
      SELECT sp_auth.credential(${input.email}::text) AS verifier
    `);
    const verifier = row.verifier;
    const valid = await verifyPassword(
      verifier ?? (await this.dummyVerifier),
      input.password,
    );
    if (!valid || verifier === null) throw new UnauthorizedException();
    const proof = createHash("sha256").update(verifier).digest("hex");
    const session = await this.sessions.issue(input.email, proof, previous);
    return { ...session, returnTo };
  }
}
