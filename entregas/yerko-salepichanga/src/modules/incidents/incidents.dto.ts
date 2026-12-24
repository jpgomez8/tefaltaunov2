import { ApiProperty } from "@nestjs/swagger";
import { Transform } from "class-transformer";
import { IsIn, IsString, IsUUID, Length } from "class-validator";
export class ReplyDto {
  @ApiProperty({ minLength: 1, maxLength: 2000 })
  @Transform(({ value }: { value: unknown }) =>
    typeof value === "string" ? value.trim() : value,
  )
  @IsString()
  @Length(1, 2000)
  descripcion!: string;
}
export class IncidentDto extends ReplyDto {
  @ApiProperty({ format: "uuid" }) @IsUUID() jugador_id!: string;
  @ApiProperty({
    enum: [
      "CONDUCTA_INADECUADA",
      "AGRESION_VERBAL",
      "AGRESION_FISICA",
      "INFORMACION_FALSA",
      "DISCRIMINACION",
      "OTRO",
    ],
  })
  @IsIn([
    "CONDUCTA_INADECUADA",
    "AGRESION_VERBAL",
    "AGRESION_FISICA",
    "INFORMACION_FALSA",
    "DISCRIMINACION",
    "OTRO",
  ])
  categoria!: string;
}
