// @ts-check
import { test, expect } from "@playwright/test";
import { openSectorMenu, waitForAppReady } from "./lib";

test.describe("homepage", () => {
  test("has expected title", async ({ page }) => {
    await page.goto("/");

    await expect(page).toHaveTitle(/Ecobalyse/);
  });

  test("sector menu hides legacy simulators", async ({ page }) => {
    await page.goto("/");
    await waitForAppReady(page);

    const sectorMenu = await openSectorMenu(page);
    await expect(sectorMenu.getByRole("link", { name: "Habillement", exact: true })).toHaveCount(0);
    await expect(sectorMenu.locator('a[href="#/food"]')).toHaveCount(0);
    await expect(
      sectorMenu.getByRole("link", { name: "Habillement (version stable 7.0.0)" }),
    ).toBeVisible();
    await expect(
      sectorMenu.getByRole("link", { name: "Produits alimentaires", exact: true }),
    ).toBeVisible();
  });

  test("food callout button", async ({ page }) => {
    await page.goto("/");

    await page.getByTestId("food-callout-button").click();

    await expect(page.getByTestId("score-card")).toBeVisible();
  });

  test("object callout button", async ({ page }) => {
    await page.goto("/");

    await page.getByTestId("object-callout-button").click();

    await expect(page.getByTestId("score-card")).toBeVisible();
  });
});
