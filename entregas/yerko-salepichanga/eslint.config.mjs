import tseslint from "typescript-eslint";

export default [
  { ignores: ["src/database/generated/**", "dist/**", "coverage/**"] },
  ...tseslint.configs.recommended,
];
