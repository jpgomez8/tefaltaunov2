import {
  ArgumentsHost,
  Catch,
  ExceptionFilter,
  HttpException,
  INestApplication,
  Logger,
  ValidationPipe,
} from "@nestjs/common";
import { ConfigService } from "@nestjs/config";
import { DocumentBuilder, SwaggerModule } from "@nestjs/swagger";
import cookieParser from "cookie-parser";
import express from "express";
import helmet from "helmet";
import { randomUUID } from "node:crypto";
import type { NextFunction, Request, Response } from "express";

@Catch()
class HttpErrorFilter implements ExceptionFilter {
  private readonly logger = new Logger(HttpErrorFilter.name);

  catch(error: unknown, host: ArgumentsHost) {
    const response = host.switchToHttp().getResponse<Response>();
    const status = error instanceof HttpException ? error.getStatus() : 500;
    const requestId = response.getHeader("x-request-id");
    if (status >= 500)
      this.logger.error({ event: "http_error", status, requestId });
    response.status(status).json({
      statusCode: status,
      code:
        status === 400
          ? "INVALID_REQUEST"
          : status === 503
            ? "UNAVAILABLE"
            : status >= 500
              ? "INTERNAL_ERROR"
              : "REQUEST_REJECTED",
      requestId,
    });
  }
}

export function configureHttp(app: INestApplication) {
  const config = app.get(ConfigService);
  const logger = new Logger("HTTP");
  app.use((request: Request, response: Response, next: NextFunction) => {
    const requestId = randomUUID();
    const start = performance.now();
    response.setHeader("x-request-id", requestId);
    response.setHeader("Cache-Control", "no-store");
    response.once("finish", () =>
      logger.log({
        event: "http_request",
        requestId,
        method: request.method,
        status: response.statusCode,
        durationMs: Math.round(performance.now() - start),
      }),
    );
    next();
  });
  app.use(
    helmet({
      strictTransportSecurity:
        config.get("NODE_ENV") === "production" ? undefined : false,
      contentSecurityPolicy:
        config.get("NODE_ENV") === "production"
          ? undefined
          : {
              directives: { upgradeInsecureRequests: null },
            },
    }),
  );
  app.use(cookieParser());
  app.use(express.json({ limit: "16kb" }));
  app.use(express.urlencoded({ limit: "16kb", extended: false }));
  const origins = config.getOrThrow<string[]>("CORS_ORIGINS");
  app.enableCors({
    origin: (
      origin: string | undefined,
      callback: (error: Error | null, allowed: boolean) => void,
    ) => callback(null, origin !== undefined && origins.includes(origin)),
    methods: ["GET", "HEAD", "OPTIONS"],
    allowedHeaders: ["Content-Type"],
    exposedHeaders: ["X-Request-Id"],
    credentials: false,
  });
  app.setGlobalPrefix("api/v1");
  app.useGlobalPipes(
    new ValidationPipe({
      transform: true,
      whitelist: true,
      forbidNonWhitelisted: true,
    }),
  );
  app.useGlobalFilters(new HttpErrorFilter());
  if (config.get("NODE_ENV") === "development") {
    const options = new DocumentBuilder()
      .addCookieAuth(
        "sp_session",
        { type: "apiKey", in: "cookie" },
        "sp_session",
      )
      .setTitle("SalePichanga API")
      .setVersion("1")
      .build();
    SwaggerModule.setup(
      "api/v1/docs",
      app,
      SwaggerModule.createDocument(app, options),
    );
  }
}
