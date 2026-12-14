import { test, expect } from "@playwright/test";

test("the materials stage includes microfibers", async ({ page }) => {
  await page.goto("/#/apparel/simulator");
  await page.getByRole("button", { name: "Ajouter un composant" }).click();
  await page.getByRole("option", { name: "Production de fibres de coton" }).click();

  // The cotton fixture has 1,674 base points and 42 microfiber points per kg.
  const materials = page.getByRole("row", { name: /Matières premières/ });
  await expect(materials).toHaveAttribute("title", /\(1\s716\sPts\)/);
});
