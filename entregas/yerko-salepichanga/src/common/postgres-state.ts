import { Prisma } from "../database/generated/client";

export function sqlState(error: unknown): string | undefined {
  if (
    !(error instanceof Prisma.PrismaClientKnownRequestError) ||
    error.code !== "P2010"
  )
    return undefined;
  const adapter = error.meta?.driverAdapterError as
    { cause?: { originalCode?: string } } | undefined;
  return (
    adapter?.cause?.originalCode ??
    (typeof error.meta?.code === "string" ? error.meta.code : undefined)
  );
}
