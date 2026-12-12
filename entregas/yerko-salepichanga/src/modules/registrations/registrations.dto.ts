import { ApiPropertyOptional } from "@nestjs/swagger";
import { IsIn, IsString, MaxLength, ValidateIf } from "class-validator";
import { PageDto } from "../encounters/encounters.dto";

export const registrationStates = [
  "PENDIENTE",
  "CONFIRMADA",
  "RECHAZADA",
  "RETIRADA",
  "VENCIDA",
  "BAJA_JUGADOR",
  "CANCELADA_PARTIDO",
] as const;
export type RegistrationState = (typeof registrationStates)[number];

export class ApplyDto {
  @ApiPropertyOptional({ maxLength: 500 })
  @ValidateIf((_, v) => v !== undefined)
  @IsString()
  @MaxLength(500)
  mensaje?: string;
}

export class RegistrationFilterDto extends PageDto {
  @ApiPropertyOptional({ enum: registrationStates })
  @ValidateIf((_, v) => v !== undefined)
  @IsIn(registrationStates)
  estado?: RegistrationState;
}
