import { ApiPropertyOptional } from "@nestjs/swagger";
import { Transform } from "class-transformer";
import { IsString, Length, Matches, ValidateIf } from "class-validator";
import { trim } from "../auth/auth.dto";

export class UpdateProfileDto {
  @ApiPropertyOptional({ type: String, minLength: 1, maxLength: 100 })
  @ValidateIf((_object, value) => value !== undefined)
  @Transform(trim)
  @IsString()
  @Length(1, 100)
  nombres?: string;

  @ApiPropertyOptional({ type: String, minLength: 1, maxLength: 100 })
  @ValidateIf((_object, value) => value !== undefined)
  @Transform(trim)
  @IsString()
  @Length(1, 100)
  apellidos?: string;

  @ApiPropertyOptional({ type: String, minLength: 1, maxLength: 100 })
  @ValidateIf((_object, value) => value !== undefined)
  @Transform(trim)
  @IsString()
  @Length(1, 100)
  nombre_publico?: string;

  @ApiPropertyOptional({ type: String, nullable: true })
  @ValidateIf((_object, value) => value !== undefined && value !== null)
  @IsString()
  @Matches(/^\+?[0-9]{7,19}$/)
  telefono?: string | null;
}

export class PublicProfileDto {
  nombre_publico!: string;
}
