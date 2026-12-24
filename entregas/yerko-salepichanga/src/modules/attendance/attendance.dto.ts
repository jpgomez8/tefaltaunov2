import { ApiProperty } from "@nestjs/swagger";
import { IsIn } from "class-validator";

export class AttendanceDto {
  @ApiProperty({ enum: ["PRESENTE", "AUSENTE"] })
  @IsIn(["PRESENTE", "AUSENTE"])
  estado!: "PRESENTE" | "AUSENTE";
}
