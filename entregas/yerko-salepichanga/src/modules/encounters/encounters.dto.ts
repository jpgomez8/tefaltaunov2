import { ApiProperty, ApiPropertyOptional, PartialType } from "@nestjs/swagger";
import { Type } from "class-transformer";
import {
  IsDateString,
  IsInt,
  IsOptional,
  IsString,
  IsUUID,
  Matches,
  Max,
  MaxLength,
  Min,
  ValidateIf,
} from "class-validator";

const withOffset = /(?:Z|[+-]\d{2}:\d{2})$/i;
const present = (_: unknown, value: unknown) => value !== undefined;

export class PageDto {
  @ApiPropertyOptional({ minimum: 0, maximum: 5000 })
  @Type(() => Number)
  @IsOptional()
  @IsInt()
  @Min(0)
  @Max(5000)
  offset?: number;
}

export class PlaceFilterDto extends PageDto {
  @ApiPropertyOptional({ format: "uuid" })
  @IsOptional()
  @IsUUID()
  comuna?: string;
}

export class EncounterFilterDto extends PlaceFilterDto {
  @ApiPropertyOptional({ format: "uuid" })
  @IsOptional()
  @IsUUID()
  actividad?: string;

  @ApiPropertyOptional({ format: "date-time", description: "Inicio inclusivo" })
  @IsOptional()
  @IsDateString({ strict: true })
  @Matches(withOffset)
  desde?: string;

  @ApiPropertyOptional({ format: "date-time", description: "Inicio exclusivo" })
  @IsOptional()
  @IsDateString({ strict: true })
  @Matches(withOffset)
  hasta?: string;
}

export class ScheduleDto {
  @ApiProperty({ format: "date-time" })
  @IsDateString({ strict: true })
  @Matches(withOffset)
  inicio_en!: string;

  @ApiProperty({ format: "date-time" })
  @IsDateString({ strict: true })
  @Matches(withOffset)
  termino_en!: string;

  @ApiPropertyOptional({ format: "date-time" })
  @ValidateIf(present)
  @IsDateString({ strict: true })
  @Matches(withOffset)
  cierre_postulaciones_en?: string;
}

export class CreateEncounterDto extends ScheduleDto {
  @ApiProperty({ format: "uuid" })
  @IsUUID()
  actividad_id!: string;

  @ApiProperty({ format: "uuid" })
  @IsUUID()
  lugar_id!: string;

  @ApiProperty({ maxLength: 150 })
  @IsString()
  @Matches(/\S/)
  @MaxLength(150)
  titulo!: string;

  @ApiPropertyOptional({ nullable: true, maxLength: 2000 })
  @IsOptional()
  @IsString()
  @MaxLength(2000)
  descripcion?: string | null;

  @ApiPropertyOptional({ nullable: true, maxLength: 2000 })
  @IsOptional()
  @IsString()
  @MaxLength(2000)
  instrucciones_privadas?: string | null;

  @ApiProperty({ minimum: 1, maximum: 2147483647 })
  @IsInt()
  @Min(1)
  @Max(2147483647)
  max_participantes!: number;

  @ApiProperty({ minimum: 1, maximum: 2147483647 })
  @IsInt()
  @Min(1)
  @Max(2147483647)
  vacantes_ofertadas!: number;

  @ApiPropertyOptional({ minimum: 0, maximum: 2147483647 })
  @ValidateIf(present)
  @IsInt()
  @Min(0)
  @Max(2147483647)
  aporte_clp?: number;
}

export class EditEncounterDto extends PartialType(CreateEncounterDto, {
  skipNullProperties: false,
}) {}

export class CancelEncounterDto {
  @ApiProperty({ maxLength: 500 })
  @IsString()
  @Matches(/\S/)
  @MaxLength(500)
  motivo!: string;
}
