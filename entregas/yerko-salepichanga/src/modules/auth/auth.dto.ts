import { ApiProperty, ApiPropertyOptional } from "@nestjs/swagger";
import { Transform } from "class-transformer";
import {
  IsEmail,
  IsString,
  Length,
  Matches,
  MaxLength,
  ValidateIf,
} from "class-validator";

export const normalizeEmail = (value: string) => value.trim().toLowerCase();
export const trim = ({ value }: { value: unknown }) =>
  typeof value === "string" ? value.trim() : value;
const normalized = ({ value }: { value: unknown }) =>
  typeof value === "string" ? normalizeEmail(value) : value;

export class LoginDto {
  @ApiProperty({ format: "email", maxLength: 255 })
  @Transform(normalized)
  @IsEmail()
  @MaxLength(255)
  email!: string;

  @ApiProperty({ format: "password", maxLength: 128, writeOnly: true })
  @IsString()
  @Length(1, 128)
  password!: string;

  @ApiPropertyOptional({ type: String })
  @ValidateIf((_object, value) => value !== undefined)
  @IsString()
  @MaxLength(100)
  returnTo?: string;
}

export class RegisterDto {
  @ApiProperty({ minLength: 1, maxLength: 100 })
  @Transform(trim)
  @IsString()
  @Length(1, 100)
  nombres!: string;

  @ApiProperty({ minLength: 1, maxLength: 100 })
  @Transform(trim)
  @IsString()
  @Length(1, 100)
  apellidos!: string;

  @ApiProperty({ minLength: 1, maxLength: 100 })
  @Transform(trim)
  @IsString()
  @Length(1, 100)
  nombre_publico!: string;

  @ApiProperty({ format: "email", maxLength: 255 })
  @Transform(normalized)
  @IsEmail()
  @MaxLength(255)
  email!: string;

  @ApiProperty({
    format: "password",
    minLength: 12,
    maxLength: 128,
    writeOnly: true,
  })
  @IsString()
  @Length(12, 128)
  password!: string;

  @ApiPropertyOptional({ type: String })
  @ValidateIf((_object, value) => value !== undefined)
  @IsString()
  @Matches(/^\+?[0-9]{7,19}$/)
  telefono?: string;
}
