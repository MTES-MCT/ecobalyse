const fs = require("fs");
const request = require("supertest");
const fixtureDataDir = `${__dirname}/../tests/fixtures`;
const app = require("../server");
const textileExamples = require(`${fixtureDataDir}/textile/examples.json`);
const sectors = require("../lib/sectors");

const e2eOutput = { food: [], textile: [] };

describe("Env", () => {
  it("should be a test environment", () => {
    // ensure the current test suite is run in the expected env!
    expect(process.env.NODE_ENV).toBe("test");
  });
});

describe("Examples data", () => {
  const exampleFiles = [
    "apparel/examples.json",
    "food2/examples.json",
    "furniture/examples.json",
    "object/examples.json",
    "veli/examples.json",
  ];

  for (const exampleFile of exampleFiles) {
    it(`${exampleFile} should be sorted by ascending category, then name`, () => {
      const examples = require(`${__dirname}/../public/data/${exampleFile}`);
      const sort_keys = examples.map((example) => [example.category, example.name]);

      expect(sort_keys).toEqual(
        [...sort_keys].sort(
          (a, b) => a[0].localeCompare(b[0], "fr") || a[1].localeCompare(b[1], "fr"),
        ),
      );
    });
  }
});

describe("Web", () => {
  it("should render the homepage", async () => {
    const response = await request(app).get("/");

    expectStatus(response, 200, "text/html");
    expect(response.text).toContain("<title>Ecobalyse</title>");
  });

  it("should deny public access to detailed impacts", async () => {
    const response = await request(app).get("/data/processes_impacts.json");

    expect(response.statusCode).toBe(404);
  });
});

describe("API", () => {
  const textileQuery = {
    countryFabric: "CN",
    countryDyeing: "CN",
    countryMaking: "CN",
    mass: 0.17,
    materials: [
      { id: "62a4d6fb-3276-4ba5-93a3-889ecd3bff84", share: 0.5 },
      { id: "9dba0e95-0c35-4f8b-9267-62ddf47d4984", share: 0.5 },
    ],
    product: "tshirt",
  };

  describe("Not found", () => {
    it("should render a 404 response", async () => {
      const response = await request(app).get("/xxx");

      expectStatus(response, 404, "text/html");
    });
  });

  describe("Common", () => {
    describe("/api", () => {
      it("should render the OpenAPI documentation", async () => {
        const response = await request(app).get("/api");

        expectStatus(response, 200);
        expect(response.body.openapi).toEqual("3.0.1");
        expect(response.body.info.title).toEqual("API Ecobalyse");
        expect(response.body.info.version).toEqual(require("../package.json").version);
      });

      it("should respond with an HTTP 400 error on invalid JSON provided", async () => {
        const response = await request(app).post("/api/textile/simulator").type("json").send("}{");

        expectStatus(response, 400);
        expect(response.body).toHaveProperty("error");
        expect(response.body.error).toHaveProperty("decoding");
        expect(response.body.error.decoding).toMatch("Format JSON invalide");
      });
    });
  });

  describe("Textile", () => {
    describe("/textile/countries", () => {
      it("should render with textile countries list", async () => {
        await expectListResponseContains("/api/textile/countries", { code: "FR", name: "France" });
      });
    });

    describe("/materials", () => {
      it("should render with materials list", async () => {
        await expectListResponseContains("/api/textile/materials", {
          id: "62a4d6fb-3276-4ba5-93a3-889ecd3bff84",
          name: "Coton",
        });
      });
    });

    describe("/products", () => {
      it("should render with products list", async () => {
        await expectListResponseContains("/api/textile/products", {
          id: "tshirt",
          name: "T-shirt / Polo",
        });
      });
    });

    describe("/simulator", () => {
      it("should accept a valid query", async () => {
        const response = await makePostRequest("/api/textile/simulator", textileQuery);

        expectStatus(response, 200);
        expect(response.body.impacts.ecs).toBeGreaterThan(0);
      });

      it("should validate the mass param", async () => {
        expectFieldErrorMessage(
          await makePostRequest("/api/textile/simulator", { ...textileQuery, mass: -1 }),
          "mass",
          /supérieure à zéro/,
        );
      });

      it("should validate the materials param", async () => {
        expectFieldErrorMessage(
          await makePostRequest("/api/textile/simulator", {
            ...textileQuery,
            materials: [{ id: "xxx", share: 1 }],
          }),
          "decoding",
          /Not a valid UUID/,
        );
      });

      it("should validate the product param", async () => {
        expectFieldErrorMessage(
          await makePostRequest("/api/textile/simulator", {}),
          "decoding",
          /a field named `product`/,
        );
      });

      it("should validate the countrySpinning param (invalid code)", async () => {
        expectFieldErrorMessage(
          await makePostRequest("/api/textile/simulator", {
            ...textileQuery,
            countrySpinning: "XX",
          }),
          "countrySpinning",
          /Code pays invalide: XX/,
        );
      });

      it("should validate the countryFabric param (invalid code)", async () => {
        expectFieldErrorMessage(
          await makePostRequest("/api/textile/simulator", {
            ...textileQuery,
            countryFabric: "XX",
          }),
          "countryFabric",
          /Code pays invalide: XX/,
        );
      });

      it("should validate the countryDyeing param (invalid code)", async () => {
        expectFieldErrorMessage(
          await makePostRequest("/api/textile/simulator", {
            ...textileQuery,
            countryDyeing: "XX",
          }),
          "countryDyeing",
          /Code pays invalide: XX/,
        );
      });

      it("should validate the countryMaking param (invalid code)", async () => {
        expectFieldErrorMessage(
          await makePostRequest("/api/textile/simulator", {
            ...textileQuery,
            countryMaking: "XX",
          }),
          "countryMaking",
          /Code pays invalide: XX/,
        );
      });

      it("should validate the disabledSteps param", async () => {
        expectFieldErrorMessage(
          await makePostRequest("/api/textile/simulator", {
            ...textileQuery,
            disabledSteps: ["xxx"],
          }),
          "decoding",
          /Code étape inconnu: xxx/i,
        );
      });

      it("should validate the dyeingProcessType param", async () => {
        expectFieldErrorMessage(
          await makePostRequest("/api/textile/simulator", {
            ...textileQuery,
            dyeingProcessType: "xxx",
          }),
          "decoding",
          /Type de teinture inconnu : xxx/i,
        );
      });

      it("should perform a simulation featuring 20 impacts for textile", async () => {
        const response = await makePostRequest("/api/textile/simulator/", textileQuery);

        expectStatus(response, 200);
        expect(Object.keys(response.body.impacts)).toHaveLength(20);
      });

      it("should validate the airTransportRatio param", async () => {
        expectFieldErrorMessage(
          await makePostRequest("/api/textile/simulator", {
            ...textileQuery,
            airTransportRatio: 2,
          }),
          "decoding",
          /doit être compris(e) entre 0 et 1 inclus/,
        );
      });

      it("should validate the makingWaste param", async () => {
        expectFieldErrorMessage(
          await makePostRequest("/api/textile/simulator", {
            ...textileQuery,
            makingWaste: 0.9,
          }),
          "makingWaste",
          /doit être compris\(e\) entre/,
        );
      });

      it("should validate the makingDeadStock param", async () => {
        expectFieldErrorMessage(
          await makePostRequest("/api/textile/simulator", {
            ...textileQuery,
            makingDeadStock: 0.9,
          }),
          "makingDeadStock",
          /taux de stocks dormants(.*)doit être compris\(e\) entre/,
        );
      });

      it("should validate the makingComplexity param", async () => {
        expectFieldErrorMessage(
          await makePostRequest("/api/textile/simulator", {
            ...textileQuery,
            makingComplexity: "bad-complexity",
          }),
          "decoding",
          /Type de complexité de fabrication inconnu : bad-complexity/,
        );
      });

      it("should validate the yarnSize param", async () => {
        expectFieldErrorMessage(
          await makePostRequest("/api/textile/simulator", { ...textileQuery, yarnSize: 0 }),
          "yarnSize",
          /titrage(.*)doit être compris\(e\) entre/,
        );
      });

      it("should validate the physicalDurability param range", async () => {
        expectFieldErrorMessage(
          await makePostRequest("/api/textile/simulator", {
            ...textileQuery,
            physicalDurability: 2,
          }),
          "physicalDurability",
          /coefficient de durabilité(.*)doit être compris\(e\) entre/,
        );
      });

      it("should validate the fabricProcess param", async () => {
        expectFieldErrorMessage(
          await makePostRequest("/api/textile/simulator", {
            ...textileQuery,
            fabricProcess: "notAFabricProcess",
          }),
          "decoding",
          /Procédé de tissage\/tricotage inconnu: notAFabricProcess/,
        );
      });

      it("should validate the surfaceMass param", async () => {
        expectFieldErrorMessage(
          await makePostRequest("/api/textile/simulator", { ...textileQuery, surfaceMass: 10 }),
          "surfaceMass",
          /masse surfacique doit être compris\(e\) entre/,
        );
      });

      it("should validate the printing param kind", async () => {
        const response = await makePostRequest("/api/textile/simulator", {
          ...textileQuery,
          printing: { kind: "pigment", ratio: 0.8 },
        });
        expectStatus(response, 200);
      });

      it("should validate the printing param kind", async () => {
        expectFieldErrorMessage(
          await makePostRequest("/api/textile/simulator", {
            ...textileQuery,
            printing: { kind: "bonk", ratio: 0.8 },
          }),
          "decoding",
          /Type d'impression inconnu: bonk/,
        );
      });

      it("should validate the printing param ratio (too high)", async () => {
        expectFieldErrorMessage(
          await makePostRequest("/api/textile/simulator", {
            ...textileQuery,
            printing: { kind: "pigment", ratio: 0.9 },
          }),
          "decoding",
          /doit être comprise entre 0 et 0.8/,
        );
      });

      it("should validate the printing param ratio (too low)", async () => {
        expectFieldErrorMessage(
          await makePostRequest("/api/textile/simulator", {
            ...textileQuery,
            printing: { kind: "pigment", ratio: -1 },
          }),
          "decoding",
          /doit être comprise entre 0 et 0.8/,
        );
      });

      it("should validate multiple errored parameters", async () => {
        const response = await makePostRequest("/api/textile/simulator", {
          ...textileQuery,
          countryDyeing: "BadDyeingCode",
          countrySpinning: "BadSpinningCode",
        });

        expect(Object.keys(response.body.error)).toEqual(["countryDyeing", "countrySpinning"]);
      });
    });

    describe("/simulator/ecs", () => {
      it("should accept a valid query", async () => {
        const response = await makePostRequest("/api/textile/simulator/ecs", textileQuery);

        expectStatus(response, 200);
        expect(response.body.impacts.ecs).toBeGreaterThan(0);
      });
    });

    describe("/simulator/detailed", () => {
      it("should accept a valid query", async () => {
        const response = await makePostRequest("/api/textile/simulator/detailed", textileQuery);

        expectStatus(response, 200);
        expect(response.body.lifeCycle).toHaveLength(8);
      });

      it("should expose impacts without durability", async () => {
        const response = await makePostRequest("/api/textile/simulator/detailed", textileQuery);

        expectStatus(response, 200);
        expect(response.body.impacts.ecs > response.body.impactsWithoutDurability.ecs);
      });

      it("should compute pre-treatments", async () => {
        const tShirt = textileExamples.filter(
          ({ name }) => name === "Tshirt coton (150g) - Majorant par défaut",
        )[0];
        expect(tShirt).toBeTruthy();

        const response = await makePostRequest("/api/textile/simulator/detailed", tShirt.query);

        expectStatus(response, 200);

        const ennoblingStage = response.body.lifeCycle.filter(
          ({ label }) => label === "Ennoblissement",
        )[0];
        expect(ennoblingStage).toBeTruthy();

        expect(ennoblingStage.preTreatments.impacts.ecs).toBeCloseTo(92.7749, 2);
      });
    });

    describe("End to end textile simulations", () => {
      const e2eTextile = require(`${__dirname}/e2e-textile.json`);

      for (const { name, query, impacts } of e2eTextile) {
        it(name, async () => {
          const response = await makePostRequest("/api/textile/simulator/detailed", query);
          e2eOutput.textile.push({
            name,
            query,
            impacts: response.status === 200 ? response.body.impacts : {},
          });
          expectStatus(response, 200);
          expect(response.body.impacts).toEqual(impacts);
        });
      }
    });

    describe("Changing the fabric process", () => {
      const jeanQuery = {
        mass: 0.45,
        product: "jean",
        fabricProcess: "weaving",
        materials: [{ id: "62a4d6fb-3276-4ba5-93a3-889ecd3bff84", share: 1 }],
        countryFabric: "TR",
        countryDyeing: "TR",
        countryMaking: "TR",
        fading: true,
      };

      it("should change the waste", async () => {
        let response = await makePostRequest("/api/textile/simulator/detailed", jeanQuery);
        expectStatus(response, 200);
        let fabricLifeCycle = response.body.lifeCycle.find((l) => l.label == "Tissage & Tricotage");
        const weavingWaste = fabricLifeCycle.waste;

        response = await makePostRequest("/api/textile/simulator/detailed", {
          ...jeanQuery,
          fabricProcess: "knitting-mix",
        });
        expectStatus(response, 200);
        fabricLifeCycle = response.body.lifeCycle.find((l) => l.label == "Tissage & Tricotage");
        expect(fabricLifeCycle.waste).toBeLessThan(weavingWaste);
      });
    });

    describe("Textile product examples checks", () => {
      const textileExamples = require(`${fixtureDataDir}/textile/examples.json`);

      for (const { name, query } of textileExamples) {
        it(name, async () => {
          const response = await makePostRequest("/api/textile/simulator", query);
          expect(response.body.error).toBeUndefined();
          expectStatus(response, 200);
        });
      }
    });
  });

  describe("Food", () => {
    describe("/food/countries", () => {
      it("should render with food countries list", async () => {
        await expectListResponseContains("/api/food/countries", { code: "FR", name: "France" });
      });
    });

    describe("/food/ingredients", () => {
      it("should render with ingredients list", async () => {
        await expectListResponseContains("/api/food/ingredients", {
          id: "8f3863e7-f981-4367-90a2-e1aaa096a6e0",
          name: "Lait FR (2025)",
          defaultOrigin: "France",
        });
      });
    });

    describe("/food/packagings", () => {
      it("should render with packagings list", async () => {
        await expectListResponseContains("/api/food/packagings", {
          id: "09bf8c91-b95e-4bd3-aaf3-4c5450f74ae7",
          name: "Sachet en plastique (PE) flow pack et étui carton pour pizza, réfrigérée - 380g",
        });
      });
    });

    describe("/food/transforms", () => {
      it("should render with transforms list", async () => {
        await expectListResponseContains("/api/food/transforms", {
          id: "a2836bb8-7f45-5cfa-bb00-8b38046291cf",
          name: "Cuisson",
        });
      });
    });

    describe("/food", () => {
      describe("POST", () => {
        it("should compute 20 impacts", async () => {
          const response = await makePostRequest("/api/food", {
            ingredients: [
              { id: "cf30d3bc-e99c-418a-b7e3-89a894d410a5", mass: 120 },
              { id: "38788025-a65e-4edf-a92f-aab0b89b0d61", mass: 140 },
              { id: "8f3863e7-f981-4367-90a2-e1aaa096a6e0", mass: 60 },
              { id: "4d5198e7-413a-4ae2-8448-535aa3b302ae", mass: 225 },
            ],
            transform: {
              id: "a2836bb8-7f45-5cfa-bb00-8b38046291cf",
              mass: 545,
            },
            packaging: [
              {
                id: "09bf8c91-b95e-4bd3-aaf3-4c5450f74ae7",
                amount: 105,
              },
            ],
            distribution: "ambient",
            preparation: ["refrigeration"],
          });

          expectStatus(response, 200);
          expect(Object.keys(response.body.results.total)).toHaveLength(20);
        });
      });

      it("should validate an ingredient id", async () => {
        expectFieldErrorMessage(
          await makePostRequest("/api/food", {
            ingredients: [{ id: "invalid", mass: 268 }],
          }),
          "decoding",
          /Not a valid UUID/,
        );
      });

      it("should validate an ingredient mass", async () => {
        expectFieldErrorMessage(
          await makePostRequest("/api/food", {
            ingredients: [{ id: "4d5198e7-413a-4ae2-8448-535aa3b302ae", mass: -1 }],
          }),
          "ingredients",
          /masse doit être supérieure à zéro/,
        );
      });

      it("should validate an ingredient country code", async () => {
        expectFieldErrorMessage(
          await makePostRequest("/api/food", {
            ingredients: [
              {
                country: "BadCountryCode",
                id: "4d5198e7-413a-4ae2-8448-535aa3b302ae",
                mass: 123,
              },
            ],
          }),
          "ingredients",
          /Code pays invalide: BadCountryCode/,
        );
      });

      it("should validate an ingredient transport by plane value", async () => {
        expectFieldErrorMessage(
          await makePostRequest("/api/food", {
            ingredients: [
              {
                byPlane: "badValue",
                country: "RLA",
                id: "db0e5f44-34b4-4160-b003-77c828d75e60",
                mass: 123,
              },
            ],
          }),
          "decoding",
          /Transport par avion inconnu : badValue/,
        );
      });

      it("should validate an ingredient transport by plane", async () => {
        expectFieldErrorMessage(
          await makePostRequest("/api/food", {
            ingredients: [
              {
                byPlane: "byPlane",
                country: "RLA",
                id: "4d5198e7-413a-4ae2-8448-535aa3b302ae",
                mass: 123,
              },
            ],
          }),
          "general",
          /Impossible de spécifier un acheminement par avion pour cet ingrédient, son origine par défaut ne le permet pas/,
        );
      });

      it("should validate a transform code", async () => {
        expectFieldErrorMessage(
          await makePostRequest("/api/food", {
            ingredients: [{ id: "4d5198e7-413a-4ae2-8448-535aa3b302ae", mass: 268 }],
            transform: { id: "invalid", mass: 268 },
          }),
          "decoding",
          /\"invalid\" Not a valid UUID/,
        );
      });

      it("should validate a transform mass", async () => {
        expectFieldErrorMessage(
          await makePostRequest("/api/food", {
            ingredients: [{ id: "4d5198e7-413a-4ae2-8448-535aa3b302ae", mass: 268 }],
            transform: { id: "a2836bb8-7f45-5cfa-bb00-8b38046291cf", mass: -1 },
          }),
          "transform",
          /masse doit être supérieure à zéro/,
        );
      });

      it("should validate a packaging code", async () => {
        expectFieldErrorMessage(
          await makePostRequest("/api/food", {
            ingredients: [{ id: "4d5198e7-413a-4ae2-8448-535aa3b302ae", mass: 268 }],
            packaging: [{ id: "invalid", amount: 10 }],
          }),
          "decoding",
          /\"invalid\" Not a valid UUID/,
        );
      });

      it("should validate a packaging mass", async () => {
        expectFieldErrorMessage(
          await makePostRequest("/api/food", {
            ingredients: [{ id: "4d5198e7-413a-4ae2-8448-535aa3b302ae", mass: 268 }],
            packaging: [{ id: "09bf8c91-b95e-4bd3-aaf3-4c5450f74ae7", amount: -1 }],
          }),
          "packaging",
          /quantité doit être supérieure à zéro/,
        );
      });

      it("should validate a distribution storage type", async () => {
        expectFieldErrorMessage(
          await makePostRequest("/api/food", {
            ingredients: [{ id: "4d5198e7-413a-4ae2-8448-535aa3b302ae", mass: 268 }],
            distribution: "invalid",
          }),
          "decoding",
          /Choix invalide pour la distribution : invalid/,
        );
      });

      it("should validate a consumption preparation technique id", async () => {
        expectFieldErrorMessage(
          await makePostRequest("/api/food", {
            ingredients: [{ id: "4d5198e7-413a-4ae2-8448-535aa3b302ae", mass: 268 }],
            preparation: ["invalid"],
          }),
          "decoding",
          /Préparation inconnue: invalid/,
        );
      });
    });

    describe("End to end food simulations", () => {
      const e2eFood = require(`${__dirname}/e2e-food.json`);

      for (const { name, query, impacts, scoring } of e2eFood) {
        it(name, async () => {
          const response = await makePostRequest("/api/food", query);
          e2eOutput.food.push({
            name,
            query,
            impacts: response.status === 200 ? response.body.results.total : {},
            scoring: response.status === 200 ? response.body.results.scoring : {},
          });
          expectStatus(response, 200);

          // Add tolerance check for impacts
          Object.entries(impacts).forEach(([key, value]) => {
            expect(response.body.results.total[key]).toBeCloseTo(value, 12);
          });

          Object.entries(scoring).forEach(([key, value]) => {
            expect(response.body.results.scoring[key]).toBeCloseTo(value, 12);
          });
        });
      }
    });

    describe("Food product examples checks", () => {
      const foodExamples = require(`${fixtureDataDir}/food/examples.json`);

      for (const { name, query } of foodExamples) {
        it(name, async () => {
          const response = await makePostRequest("/api/food", query);
          expect(response.body.error).toBeUndefined();
          expectStatus(response, 200);
        });
      }
    });
  });

  describe("Generic", () => {
    const previousSectionFlags = {};

    beforeAll(() => {
      previousSectionFlags.food2 = process.env.ENABLE_FOOD2_SECTION;
      previousSectionFlags.object = process.env.ENABLE_OBJECTS_SECTION;
      previousSectionFlags.veli = process.env.ENABLE_VELI_SECTION;
      process.env.ENABLE_FOOD2_SECTION = "True";
      process.env.ENABLE_OBJECTS_SECTION = "True";
      process.env.ENABLE_VELI_SECTION = "True";
    });

    afterAll(() => {
      process.env.ENABLE_FOOD2_SECTION = previousSectionFlags.food2;
      process.env.ENABLE_OBJECTS_SECTION = previousSectionFlags.object;
      process.env.ENABLE_VELI_SECTION = previousSectionFlags.veli;
    });

    describe("enabled section gates", () => {
      const previous = {};

      beforeEach(() => {
        previous.food2 = process.env.ENABLE_FOOD2_SECTION;
        previous.object = process.env.ENABLE_OBJECTS_SECTION;
        previous.veli = process.env.ENABLE_VELI_SECTION;
      });

      afterEach(() => {
        process.env.ENABLE_FOOD2_SECTION = previous.food2;
        process.env.ENABLE_OBJECTS_SECTION = previous.object;
        process.env.ENABLE_VELI_SECTION = previous.veli;
      });

      it("should list enabled generic sectors", async () => {
        process.env.ENABLE_FOOD2_SECTION = "True";
        process.env.ENABLE_OBJECTS_SECTION = "False";
        process.env.ENABLE_VELI_SECTION = "True";

        const response = await request(app)
          .get("/api/generic/scopes")
          .set("Authorization", "Bearer 1234567890");

        expectStatus(response, 200);
        expect(response.body).toEqual([
          { id: "apparel", name: "Habillement" },
          { id: "food2", name: "Alimentaire BÉTA" },
          { id: "furniture", name: "Ameublement" },
          { id: "veli", name: "Mobilité" },
        ]);
      });

      it("should reject a disabled generic sector with 403", async () => {
        process.env.ENABLE_FOOD2_SECTION = "False";

        const response = await request(app)
          .get("/api/food2/countries")
          .set("Authorization", "Bearer 1234567890");

        expectStatus(response, 403);
        expect(response.body).toEqual({
          error: { scope: 'Le périmètre "food2" n\'est pas activé sur cette instance.' },
          documentation: "https://ecobalyse.beta.gouv.fr/#/api",
        });
      });
    });

    describe("/object/countries", () => {
      it("should respond with object countries list", async () => {
        await expectListResponseWithObjectKeys("/api/object/countries", ["code", "name"]);
      });
    });

    describe("/object/catalog", () => {
      it("should respond with object catalog components", async () => {
        await expectListResponseWithObjectKeys("/api/object/catalog", ["id", "name"]);
      });
    });

    describe("/apparel/categories", () => {
      it("should respond with apparel product categories, featuring deadstocks", async () => {
        await expectListResponseWithObjectKeys("/api/apparel/categories", [
          "id",
          "label",
          "deadstocks",
        ]);
      });
    });

    describe("/food2/categories", () => {
      it("should respond with food2 product categories", async () => {
        await expectListResponseWithObjectKeys("/api/food2/categories", ["id", "label"]);
      });

      it("should not expose a deadstocks key", async () => {
        const response = await request(app)
          .get("/api/food2/categories")
          .set("Authorization", "Bearer 1234567890");

        expect(response.body).not.toHaveLength(0);
        expect(response.body[0]).not.toHaveProperty("deadstocks");
      });
    });

    describe("/object/processes/material", () => {
      it("should respond materials with a unit", async () => {
        await expectListResponseWithObjectKeys("/api/object/processes/material", [
          "id",
          "name",
          "categories",
          "unit",
        ]);
      });
    });

    describe("/object/processes/transform/{materialType}", () => {
      it("should respond object transform processes for a material type", async () => {
        await expectListResponseWithObjectKeys("/api/object/processes/transform/pp", [
          "id",
          "name",
          "unit",
          "categories",
        ]);
      });

      it("should reject an invalid materialType", async () => {
        const response = await request(app)
          .get("/api/object/processes/transform/invalid-material-type")
          .set("Authorization", "Bearer 1234567890");

        expectFieldErrorMessage(
          response,
          "materialType",
          /Type de matière non supporté: invalid-material-type/,
        );
      });
    });

    describe("/food2/processes/transform/{materialType}", () => {
      it("should respond food2 transform processes for a material type", async () => {
        await expectListResponseObjectMatch(
          "/api/food2/processes/transform/fruits_and_vegetables",
          ({ categories }) => categories.includes("material_type:fruits_and_vegetables"),
        );
      });
    });

    describe("/object/processes/packaging", () => {
      it("should respond with object packaging processes", async () => {
        await expectListResponseWithObjectKeys("/api/object/processes/packaging", ["id", "name"]);
      });
    });

    describe("/veli/processes/assembly", () => {
      it("should respond with veli assembly processes", async () => {
        await expectListResponseWithObjectKeys("/api/veli/processes/packaging", ["id", "name"]);
      });
    });

    describe("/food2/processes/distribution", () => {
      it("should respond with food2 distribution processes", async () => {
        await expectListResponseWithObjectKeys("/api/food2/processes/distribution", ["id", "name"]);
      });
    });

    describe("/food2/processes/consumption", () => {
      it("should respond with food2 consumption processes", async () => {
        await expectListResponseWithObjectKeys("/api/food2/processes/consumption", ["id", "name"]);
      });
    });

    describe("/food2/simulator consumptions", () => {
      const ovenCookingId = "a49670fc-0642-43f6-a673-fe15dc7d88da";
      const pizzaPackagingId = "fa775270-4bc7-4f6d-a9d3-c80ed05ed90c";

      it("should accept a productmassdependent consumption as a uuid", async () => {
        const response = await makePostRequest("/api/food2/simulator", {
          components: [],
          consumptions: [ovenCookingId],
        });
        expect(response.body.error).toBeUndefined();
        expectStatus(response, 200);
      });

      it("should reject a productmassdependent consumption with an amount", async () => {
        const response = await makePostRequest("/api/food2/simulator", {
          components: [],
          consumptions: [{ amount: 1, processId: ovenCookingId }],
        });
        expectFieldErrorMessage(response, "decoding", /amount n'est pas accepté/);
      });

      it("should reject a non-productmassdependent consumption without an amount", async () => {
        const response = await makePostRequest("/api/food2/simulator", {
          components: [],
          consumptions: [pizzaPackagingId],
        });
        expectFieldErrorMessage(response, "decoding", /amount est requis/);
      });
    });

    describe("generic simulator response", () => {
      const compote = require(`${fixtureDataDir}/food2/examples.json`).find(
        ({ name }) => name === "Lot de 4 pots de compote pomme banane",
      );

      it("should break the score down into subscores, stages, complements and composition", async () => {
        const response = await makePostRequest("/api/food2/simulator", compote.query);

        expectStatus(response, 200);
        const { body } = response;

        // Notes:
        // - non-aggregated Ecoinvent impacts carry 0.42 as fake values, so normalized protection
        //   areas are *not* on the ecs scale
        // - stages + complements still rebuild ecs
        expectMostlyEqual(sumValues(body.stages) + body.subscores.complements, body.score.ecs);
        expectMostlyEqual(sumValues(body.complements), body.score.complements);
        expectMostlyEqual(body.score.complements, body.subscores.complements);
        expect(body.productMass).toEqual(expect.any(Number));
        expect(Object.keys(body.stages)).toEqual([
          "materials",
          "transform",
          "assembly",
          "packaging",
          "transports",
          "distribution",
          "usage",
          "endOfLife",
        ]);

        const compositionComplements = body.composition.reduce(
          (total, item) => total + sumValues(item.complements),
          0,
        );
        expectMostlyEqual(compositionComplements, sumValues(body.complements));
        expect(body.composition.length).toBe(compote.query.components.length);
        for (const item of body.composition) {
          expectMostlyEqual(sumValues(item.complements), item.score.complements);
        }
      });

      it("should divide impacts by the durability coefficient", async () => {
        const query = {
          components: [{ id: "c5d86519-e56a-4ad7-aada-d4f7fffd5628", quantity: 1 }],
        };
        const defaultDurability = await makePostRequest("/api/object/simulator", query);
        expectStatus(defaultDurability, 200);

        const increasedDurability = await makePostRequest("/api/object/simulator", {
          ...query,
          durability: 1.5,
        });
        expectStatus(increasedDurability, 200);

        // note: 1.5 durability = impacts / 1.5
        expectMostlyEqual(
          increasedDurability.body.score.ecs * 1.5,
          defaultDurability.body.score.ecs,
        );
        expectMostlyEqual(
          increasedDurability.body.composition[0].score.ecs * 1.5,
          defaultDurability.body.composition[0].score.ecs,
        );
        expectMostlyEqual(
          increasedDurability.body.subscores.climate * 1.5,
          defaultDurability.body.subscores.climate,
        );
      });

      it("should not apply durability to use stage impacts", async () => {
        const component = { id: "c5d86519-e56a-4ad7-aada-d4f7fffd5628", quantity: 1 };
        const useConsumption = {
          amount: 1,
          processId: "cefc9a3c-1bb2-50a4-a3ce-f56b891f764a",
        };
        const withoutUse = { components: [component], consumptions: [] };
        const withUse = { components: [component], consumptions: [useConsumption] };

        const baseWithoutUse = await makePostRequest("/api/object/simulator", withoutUse);
        const baseWithUse = await makePostRequest("/api/object/simulator", withUse);
        const durableWithoutUse = await makePostRequest("/api/object/simulator", {
          ...withoutUse,
          durability: 1.5,
        });
        const durableWithUse = await makePostRequest("/api/object/simulator", {
          ...withUse,
          durability: 1.5,
        });

        expectStatus(baseWithoutUse, 200);
        expectStatus(baseWithUse, 200);
        expectStatus(durableWithoutUse, 200);
        expectStatus(durableWithUse, 200);

        const rawUseScore = baseWithUse.body.score.ecs - baseWithoutUse.body.score.ecs;
        const rawUseClimate =
          baseWithUse.body.subscores.climate - baseWithoutUse.body.subscores.climate;

        expect(baseWithUse.body.stages.usage).toBeGreaterThan(0);
        expectMostlyEqual(durableWithUse.body.stages.usage, baseWithUse.body.stages.usage);
        expectMostlyEqual(
          durableWithUse.body.score.ecs,
          durableWithoutUse.body.score.ecs + rawUseScore,
        );
        expectMostlyEqual(
          durableWithUse.body.subscores.climate,
          durableWithoutUse.body.subscores.climate + rawUseClimate,
        );
        expectMostlyEqual(
          sumValues(durableWithUse.body.stages) + durableWithUse.body.subscores.complements,
          durableWithUse.body.score.ecs,
        );
        expectMostlyEqual(
          durableWithUse.body.composition[0].score.ecs * 1.5,
          baseWithUse.body.composition[0].score.ecs,
        );
      });

      it("should reject a durability coefficient outside configured sector bounds", async () => {
        expectFieldErrorMessage(
          await makePostRequest("/api/object/simulator", {
            components: [{ id: "c5d86519-e56a-4ad7-aada-d4f7fffd5628", quantity: 1 }],
            durability: 2,
          }),
          "general",
          /coefficient de durabilité(.*)doit être compris\(e\) entre 0\.5 et 1\.5/,
        );
      });
    });

    describe("unit mass", () => {
      const filmId = "c5e8e39e-276f-4a31-8289-1265af9c9a9e";
      const cardboardId = "e1631a47-95b0-46e8-bde3-0f77850fa1d1";

      function twoKilogramElements(unitMass, quantity = 1) {
        const item = {
          quantity,
          elements: [
            { amount: 1, material: filmId },
            { amount: 1, material: cardboardId },
          ],
        };

        if (unitMass !== undefined) {
          item.unitMass = unitMass;
        }

        return { components: [item] };
      }

      it("should use the sum of element amounts when unitMass is omitted", async () => {
        const response = await makePostRequest("/api/object/simulator", twoKilogramElements());

        expectStatus(response, 200);
        expectMostlyEqual(response.body.composition[0].mass, 2);
        expectMostlyEqual(response.body.productMass, 2);
      });

      it("should scale masses and impacts to a unitMass that differs from the element amounts", async () => {
        const unscaled = await makePostRequest("/api/object/simulator", twoKilogramElements());
        const scaled = await makePostRequest("/api/object/simulator", twoKilogramElements(0.5));

        expectStatus(scaled, 200);
        expectMostlyEqual(scaled.body.composition[0].mass, 0.5);
        expectMostlyEqual(scaled.body.productMass, 0.5);
        expectMostlyEqual(
          scaled.body.composition[0].score.ecs,
          unscaled.body.composition[0].score.ecs * 0.25,
        );
      });

      it("should multiply the unit mass by quantity", async () => {
        const response = await makePostRequest(
          "/api/object/simulator",
          twoKilogramElements(0.5, 2),
        );

        expectStatus(response, 200);
        expectMostlyEqual(response.body.composition[0].mass, 1);
        expectMostlyEqual(response.body.productMass, 1);
      });

      it("should scale a catalog component addressed only by id", async () => {
        const componentId = "c5d86519-e56a-4ad7-aada-d4f7fffd5628";
        const unscaled = await makePostRequest("/api/object/simulator", {
          components: [{ id: componentId, quantity: 1 }],
        });

        expectStatus(unscaled, 200);

        const half = unscaled.body.composition[0].mass / 2;
        const scaled = await makePostRequest("/api/object/simulator", {
          components: [{ id: componentId, quantity: 1, unitMass: half }],
        });

        expectStatus(scaled, 200);
        expectMostlyEqual(scaled.body.composition[0].mass, half);
        expectMostlyEqual(scaled.body.productMass, half);
        expectMostlyEqual(
          scaled.body.composition[0].score.ecs,
          unscaled.body.composition[0].score.ecs / 2,
        );
      });

      it("should reject a zero unitMass", async () => {
        expectFieldErrorMessage(
          await makePostRequest("/api/object/simulator", twoKilogramElements(0)),
          "decoding",
          /strictement positive/,
        );
      });

      it("should reject a negative unitMass", async () => {
        expectFieldErrorMessage(
          await makePostRequest("/api/object/simulator", twoKilogramElements(-1)),
          "decoding",
          /strictement positive/,
        );
      });

      it("should treat a null unitMass as an omitted one", async () => {
        const response = await makePostRequest("/api/object/simulator", twoKilogramElements(null));

        expectStatus(response, 200);
        expectMostlyEqual(response.body.composition[0].mass, 2);
        expectMostlyEqual(response.body.productMass, 2);
      });

      it("should fail to apply unitMass when the element mass is zero", async () => {
        const response = await makePostRequest("/api/object/simulator", {
          components: [
            {
              quantity: 1,
              unitMass: 1,
              elements: [{ amount: 1, material: "a8a6df0f-483f-4690-b21f-01a0b6993637" }],
            },
          ],
        });

        expectFieldErrorMessage(
          response,
          "general",
          /masse des éléments qui le constituent est nulle/,
        );
      });
    });

    for (const sector of sectors.GENERIC_SECTORS) {
      describe(`/${sector}/simulator`, () => {
        it("should accept an empty query", async () => {
          const response = await makePostRequest(`/api/${sector}/simulator`, {});
          expect(response.body.error).toBeUndefined();
          expectStatus(response, 200);
          expect(response.body.impacts).toBeDefined();
        });

        it("should accept an empty components list", async () => {
          const response = await makePostRequest(`/api/${sector}/simulator`, { components: [] });
          expect(response.body.error).toBeUndefined();
          expectStatus(response, 200);
          expect(response.body.impacts).toBeDefined();
        });

        const examples = require(`${fixtureDataDir}/${sector}/examples.json`);

        for (const { name, query } of examples) {
          it(name, async () => {
            const response = await makePostRequest(`/api/${sector}/simulator`, query);
            expect(response.body.error).toBeUndefined();
            expectStatus(response, 200);
            expect(response.body.impacts).toBeDefined();
            expect(response.body.webUrl).toContain(`/${sector}/simulator/`);
          });
        }
      });
    }
  });
});

afterAll(() => {
  // Write the output results to new files, in case we want to update the old ones
  // with their contents.
  function writeE2eResult(key) {
    const target = `${__dirname}/e2e-${key}-output.json`;
    if (e2eOutput[key].length === 0) {
      console.error(`Not writing ${target} since it's empty`);
    } else {
      fs.writeFileSync(target, JSON.stringify(e2eOutput[key], null, 2) + "\n");
      console.info(`E2e ${key} tests output written to ${target}.`);
    }
  }

  writeE2eResult("textile");
  writeE2eResult("food");
});

// Test helpers

async function makePostRequest(path, body) {
  return await request(app).post(path).set("Authorization", "Bearer 1234567890").send(body);
}

function expectFieldErrorMessage(response, key, message) {
  expectStatus(response, 400);
  expect(response.body).toHaveProperty("error");
  expect(response.body.error).toHaveProperty(key);
  expect(response.body.error[key]).toMatch(message);
}

async function expectListResponseContains(path, object) {
  const response = await request(app).get(path).set("Authorization", "Bearer 1234567890");

  expectStatus(response, 200);
  expect(response.body).toContainObject(object);
}

async function expectListResponseObjectMatch(path, matchFunction) {
  const response = await request(app).get(path).set("Authorization", "Bearer 1234567890");

  expectStatus(response, 200);

  const list = response.body;
  expect(list).toBeInstanceOf(Array);
  expect(list.length).toBeGreaterThan(0);
  list.forEach((item) => {
    expect(matchFunction(item)).toBe(true);
  });
}

async function expectListResponseWithObjectKeys(path, keys) {
  const response = await request(app).get(path).set("Authorization", "Bearer 1234567890");

  expectStatus(response, 200);

  const list = response.body;
  expect(list).toBeInstanceOf(Array);
  expect(list.length).toBeGreaterThan(0);
  list.forEach((item) => {
    expect(item).toBeInstanceOf(Object);
    keys.forEach((key) => {
      expect(item).toHaveProperty(key);
    });
  });
}

function expectMostlyEqual(a, b, precision = 3) {
  return expect(a).toBeCloseTo(b, precision);
}

function expectStatus(response, expectedCode, type = "application/json") {
  if (response.status === 400 && expectedCode != 400) {
    expect(response.body).toHaveProperty("error", "");
  }
  expect(response.type).toBe(type);
  expect(response.statusCode).toBe(expectedCode);
}

function sumValues(object) {
  return Object.values(object).reduce((total, value) => total + value, 0);
}

// https://medium.com/@andrei.pfeiffer/jest-matching-objects-in-array-50fe2f4d6b98
expect.extend({
  toContainObject(received, argument) {
    if (this.equals(received, expect.arrayContaining([expect.objectContaining(argument)]))) {
      return {
        message: () =>
          `expected ${this.utils.printReceived(
            received,
          )} not to contain object ${this.utils.printExpected(argument)}`,
        pass: true,
      };
    }
    return {
      message: () =>
        `expected ${this.utils.printReceived(
          received,
        )} to contain object ${this.utils.printExpected(argument)}`,
      pass: false,
    };
  },
});
