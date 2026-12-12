module.exports = {
  testEnvironment: "node",
  testMatch: ["**/*.spec.ts"],
  moduleNameMapper: { "^([.]{1,2}/.*)[.]js$": "$1" },
  transform: {
    "^.+\\.ts$": [
      "ts-jest",
      {
        tsconfig: {
          module: "CommonJS",
          moduleResolution: "Node",
          isolatedModules: true,
        },
      },
    ],
  },
};
