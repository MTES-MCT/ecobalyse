module Data.Textile.Inputs exposing
    ( Inputs
    , MaterialInput
    , computeMaterialTransport
    , countryList
    , encode
    , fromQuery
    , getMaterialMicrofibersComplement
    , getOutOfEuropeEOLComplement
    , getOutOfEuropeEOLProbability
    , getTotalMicrofibersComplement
    , isFabricOfType
    , toQuery
    , toString
    )

import Data.Common.EncodeUtils as EU
import Data.Component as Component exposing (Item)
import Data.Country as Country exposing (Country)
import Data.Country.Code as CountryCode
import Data.Db exposing (Db)
import Data.Format as DataFormat
import Data.Impact as Impact exposing (Impact)
import Data.ImpactSet as ImpactSet
import Data.Process as Process
import Data.Split as Split exposing (Split)
import Data.Textile.Dyeing as Dyeing exposing (ProcessType)
import Data.Textile.Economics as Economics
import Data.Textile.Fabric as Fabric exposing (Fabric)
import Data.Textile.MakingComplexity as MakingComplexity exposing (MakingComplexity)
import Data.Textile.Material as Material exposing (Material)
import Data.Textile.Material.Origin as Origin exposing (Origin)
import Data.Textile.Material.Spinning as Spinning exposing (Spinning)
import Data.Textile.Printing as Printing exposing (Printing)
import Data.Textile.Product as Product exposing (Product)
import Data.Textile.Query exposing (MaterialQuery, Query)
import Data.Textile.Stage.Label as Label exposing (Label)
import Data.Textile.WellKnown exposing (WellKnown)
import Data.Transport as Transport exposing (Distances, Transport)
import Data.Unit as Unit
import Json.Encode as Encode
import Mass exposing (Mass)
import Quantity
import Result.Extra as RE


type alias MaterialInput =
    { country : Maybe Country
    , material : Material
    , share : Split
    , spinning : Maybe Spinning
    }


type alias Inputs =
    { airTransportRatio : Maybe Split
    , business : Maybe Economics.Business
    , countryDistribution : Country
    , countryDyeing : Country
    , countryEndOfLife : Country
    , countryFabric : Country
    , countryMaking : Country

    -- TODO: countryMaterial isn't used anymore, but we still need it because `countryList` uses it,
    -- which in turn is used to build the lifecycle, which needs a country for each stage.
    , countryMaterial : Country
    , countrySpinning : Country
    , countryUse : Country

    -- Note: decoded from the `disabledSteps` JSON key for backward compatibility
    , disabledStages : List Label
    , dyeingProcessType : Maybe ProcessType
    , fabricProcess : Maybe Fabric
    , fading : Maybe Bool
    , makingComplexity : Maybe MakingComplexity
    , makingDeadStock : Maybe Split
    , makingWaste : Maybe Split
    , mass : Mass
    , materials : List MaterialInput
    , numberOfReferences : Maybe Int
    , physicalDurability : Maybe Unit.PhysicalDurability
    , price : Maybe Economics.Price
    , printing : Maybe Printing
    , product : Product
    , surfaceMass : Maybe Unit.SurfaceMass
    , trims : List Item
    , upcycled : Bool
    , yarnSize : Maybe Unit.YarnSize
    }


fromMaterialQuery : List Material -> List Country -> List MaterialQuery -> Result String (List MaterialInput)
fromMaterialQuery materials countries =
    List.map
        (\{ country, id, share, spinning } ->
            let
                countryResult =
                    case country of
                        Just countryCode ->
                            Country.findByCode countryCode countries
                                |> Result.map Just

                        Nothing ->
                            Ok Nothing
            in
            Result.map2
                (\material_ country_ ->
                    { country = country_
                    , material = material_
                    , share = share
                    , spinning = spinning
                    }
                )
                (Material.findById id materials)
                countryResult
        )
        >> RE.combine


toMaterialQuery : List MaterialInput -> List MaterialQuery
toMaterialQuery =
    List.map
        (\{ country, material, share, spinning } ->
            { country = country |> Maybe.andThen (.code >> toQueryCountryCode)
            , id = material.id
            , share = share
            , spinning = spinning
            }
        )


getMainMaterial : List MaterialInput -> Result String Material
getMainMaterial =
    List.sortBy (.share >> Split.toFloat >> negate)
        >> List.head
        >> Maybe.map .material
        >> Result.fromMaybe "La liste de matières est vide."


getMainMaterialCountry : List Country -> List MaterialInput -> Result String Country
getMainMaterialCountry countries =
    getMainMaterial
        >> Result.andThen
            (\{ defaultCountry } ->
                Country.findByCode defaultCountry countries
            )


fromQuery : Db -> Query -> Result String Inputs
fromQuery { countries, textile } query =
    let
        materials_ =
            query.materials
                |> fromMaterialQuery textile.materials countries

        franceResult =
            Country.findByCode CountryCode.france countries

        unknownCountryResult =
            Country.findByCode CountryCode.unknown countries

        mainMaterialCountry =
            materials_
                |> Result.andThen (getMainMaterialCountry countries)
                |> RE.orElse unknownCountryResult

        getCountryResult fallbackResult maybeCode =
            case maybeCode of
                Just code ->
                    Country.findByCode code countries

                Nothing ->
                    fallbackResult

        trims =
            case query.trims of
                Just customTrims ->
                    Ok customTrims

                Nothing ->
                    textile.products
                        |> Product.findById query.product
                        |> Result.map .trims
    in
    Ok Inputs
        |> RE.andMap (Ok query.airTransportRatio)
        |> RE.andMap (Ok query.business)
        -- The distribution country is always France
        |> RE.andMap franceResult
        |> RE.andMap (getCountryResult unknownCountryResult query.countryDyeing)
        -- The end of life country is always France
        |> RE.andMap franceResult
        |> RE.andMap (getCountryResult unknownCountryResult query.countryFabric)
        |> RE.andMap (getCountryResult unknownCountryResult query.countryMaking)
        -- Material country is constrained to be the first material's default country
        |> RE.andMap mainMaterialCountry
        |> RE.andMap (getCountryResult unknownCountryResult query.countrySpinning)
        -- The use country is always France
        |> RE.andMap franceResult
        |> RE.andMap (Ok query.disabledStages)
        |> RE.andMap (Ok query.dyeingProcessType)
        |> RE.andMap (Ok query.fabricProcess)
        |> RE.andMap (Ok query.fading)
        |> RE.andMap (Ok query.makingComplexity)
        |> RE.andMap (Ok query.makingDeadStock)
        |> RE.andMap (Ok query.makingWaste)
        |> RE.andMap (Ok query.mass)
        |> RE.andMap materials_
        |> RE.andMap (Ok query.numberOfReferences)
        |> RE.andMap (Ok query.physicalDurability)
        |> RE.andMap (Ok query.price)
        |> RE.andMap (Ok query.printing)
        |> RE.andMap (textile.products |> Product.findById query.product)
        |> RE.andMap (Ok query.surfaceMass)
        |> RE.andMap trims
        |> RE.andMap (Ok query.upcycled)
        |> RE.andMap (Ok query.yarnSize)


toQuery : Inputs -> Query
toQuery inputs =
    { airTransportRatio = inputs.airTransportRatio
    , business = inputs.business
    , countryDyeing = toQueryCountryCode inputs.countryDyeing.code
    , countryFabric = toQueryCountryCode inputs.countryFabric.code
    , countryMaking = toQueryCountryCode inputs.countryMaking.code
    , countrySpinning = toQueryCountryCode inputs.countrySpinning.code
    , disabledStages = inputs.disabledStages
    , dyeingProcessType = inputs.dyeingProcessType
    , fabricProcess = inputs.fabricProcess
    , fading = inputs.fading
    , makingComplexity = inputs.makingComplexity
    , makingDeadStock = inputs.makingDeadStock
    , makingWaste = inputs.makingWaste
    , mass = inputs.mass
    , materials = toMaterialQuery inputs.materials
    , numberOfReferences = inputs.numberOfReferences
    , physicalDurability = inputs.physicalDurability
    , price = inputs.price
    , printing = inputs.printing
    , product = inputs.product.id
    , surfaceMass = inputs.surfaceMass
    , trims =
        if inputs.trims == inputs.product.trims then
            Nothing

        else
            Just inputs.trims
    , upcycled = inputs.upcycled
    , yarnSize = inputs.yarnSize
    }


toQueryCountryCode : CountryCode.Code -> Maybe CountryCode.Code
toQueryCountryCode c =
    if c == CountryCode.unknown then
        Nothing

    else
        Just c


stagesToStrings : WellKnown -> Inputs -> List (List String)
stagesToStrings wellKnown inputs =
    let
        ifStageEnabled label list =
            if not (List.member label inputs.disabledStages) then
                list

            else
                []
    in
    [ [ inputs.product.name
            ++ (if inputs.upcycled then
                    " remanufacturé"

                else
                    ""
               )
            ++ (case inputs.physicalDurability of
                    Just physicalDurability ->
                        ", durabilité physique " ++ DataFormat.float 3 (Unit.physicalDurabilityToFloat physicalDurability)

                    Nothing ->
                        ""
               )
      , DataFormat.kilograms inputs.mass
      ]
    , ifStageEnabled Label.Material
        [ "matière"
        , materialsToString inputs.materials
        ]
    , ifStageEnabled Label.Spinning
        [ "filature"
        , inputs.countrySpinning.name
        ]
    , case inputs.yarnSize of
        Just yarnSize ->
            [ "titrage", DataFormat.float 3 (Unit.yarnSizeInKilometers yarnSize) ++ "Nm" ]

        Nothing ->
            []
    , ifStageEnabled Label.Fabric
        [ inputs.fabricProcess
            |> Maybe.withDefault inputs.product.fabric
            |> Fabric.toLabel
        , inputs.countryFabric.name
        ]
    , ifStageEnabled Label.Ennobling
        [ "ennoblissement\u{00A0}: "
            ++ (inputs.dyeingProcessType
                    |> Dyeing.toProcess wellKnown
                    |> Process.getDisplayName
               )
        , inputs.countryDyeing.name
        ]
    , ifStageEnabled Label.Ennobling
        [ "impression"
        , case inputs.printing of
            Just printing ->
                "impression " ++ Printing.toFullLabel printing ++ "\u{00A0}: " ++ inputs.countryDyeing.name

            Nothing ->
                "non"
        ]
    , ifStageEnabled Label.Making
        [ "confection"
        , inputs.countryMaking.name ++ makingOptionsToString inputs
        ]
    , ifStageEnabled Label.Distribution
        [ "distribution"
        , inputs.countryDistribution.name
        ]
    , ifStageEnabled Label.Use
        [ "utilisation"
        , inputs.countryUse.name
        ]
    , ifStageEnabled Label.EndOfLife
        [ "fin de vie"
        , inputs.countryEndOfLife.name
        ]
    ]
        |> List.filter (not << List.isEmpty)


toString : WellKnown -> Inputs -> String
toString wellKnown inputs =
    inputs
        |> stagesToStrings wellKnown
        |> List.map (String.join "\u{00A0}: ")
        |> String.join ", "


materialsToString : List MaterialInput -> String
materialsToString materials =
    materials
        |> List.filter (\{ share } -> Split.toFloat share > 0)
        |> List.map
            (\{ country, material, share } ->
                let
                    countryName =
                        country
                            |> Maybe.map .name
                            |> Maybe.withDefault (" par défaut (" ++ material.geographicOrigin ++ ")")
                in
                Split.toPercentString 0 share
                    ++ "% "
                    ++ material.name
                    ++ " provenance "
                    ++ countryName
            )
        |> String.join ", "


makingOptionsToString : Inputs -> String
makingOptionsToString { airTransportRatio, fading, makingComplexity, makingDeadStock, makingWaste } =
    [ makingWaste
        |> Maybe.map (Split.toPercentString 0 >> (\s -> s ++ "\u{202F}% de perte"))
    , makingDeadStock
        |> Maybe.map (Split.toPercentString 0 >> (\s -> s ++ "\u{202F}% de stocks dormants"))
    , makingComplexity
        |> Maybe.map (\complexity -> "complexité de confection " ++ MakingComplexity.toLabel complexity)
    , airTransportRatio
        |> Maybe.andThen
            (\ratio ->
                if Split.toPercent ratio == 0 then
                    Nothing

                else
                    Just (Split.toPercentString 0 ratio ++ " de transport aérien")
            )
    , if fading == Just True then
        Just "délavé"

      else
        Nothing
    ]
        |> List.filterMap identity
        |> String.join ", "
        |> (\s ->
                if s /= "" then
                    " (" ++ s ++ ")"

                else
                    ""
           )


countryList : Inputs -> List Country
countryList inputs =
    [ inputs.countryMaterial
    , inputs.countrySpinning
    , inputs.countryFabric
    , inputs.countryDyeing
    , inputs.countryMaking
    , inputs.countryDistribution
    , inputs.countryUse
    , inputs.countryEndOfLife
    ]


getMaterialMicrofibersComplement : Mass -> MaterialInput -> Impact
getMaterialMicrofibersComplement finalProductMass { material, share } =
    -- Note: Impact is computed against the final product mass, because microfibers
    --       are always released in the environment from finished products.
    let
        materialMassInKg =
            share
                |> Split.applyToQuantity finalProductMass
                |> Mass.inKilograms
    in
    Origin.toMicrofibersComplement material.origin
        |> Quantity.multiplyBy materialMassInKg


getTotalMicrofibersComplement : Inputs -> Maybe Impact
getTotalMicrofibersComplement { mass, materials } =
    let
        impact =
            materials
                |> List.map (getMaterialMicrofibersComplement mass)
                |> Quantity.sum
    in
    if impact == Impact.none then
        Nothing

    else
        Just impact


getMaterialCategoryShare : Origin -> List MaterialInput -> Split
getMaterialCategoryShare origin =
    List.filterMap
        (\{ material, share } ->
            if material.origin == origin then
                Just (Split.toPercent share)

            else
                Nothing
        )
        >> List.sum
        >> Split.fromPercent
        >> Result.withDefault Split.zero


getOutOfEuropeEOLProbability : List MaterialInput -> Split
getOutOfEuropeEOLProbability materialInputs =
    -- We consider that the garment enters the "synthetic materials" category as
    -- soon as synthetic materials represent more than 10% of its composition.
    let
        syntheticMaterialsShare =
            materialInputs
                |> getMaterialCategoryShare Origin.Synthetic
    in
    Split.fromFloat
        (if Split.toPercent syntheticMaterialsShare >= 50 then
            0.121

         else
            0.049
        )
        |> Result.withDefault Split.zero


getOutOfEuropeEOLComplement : Inputs -> Maybe Impact
getOutOfEuropeEOLComplement { mass, materials } =
    let
        impact =
            Impact.fromFloat
                (Split.toFloat (getOutOfEuropeEOLProbability materials)
                    * Mass.inKilograms mass
                    * 5000
                )
    in
    if impact == Impact.none then
        Nothing

    else
        Just impact


computeMaterialTransport : Distances -> CountryCode.Code -> MaterialInput -> Transport
computeMaterialTransport distances nextCountryCode { country, material, share } =
    if share /= Split.zero then
        let
            emptyImpacts =
                ImpactSet.empty

            countryCode =
                country
                    |> Maybe.map .code
                    |> Maybe.withDefault material.defaultCountry
        in
        distances
            |> Transport.getTransportBetweenLegacy emptyImpacts countryCode nextCountryCode

    else
        Transport.default ImpactSet.empty


isFabricOfType : Fabric -> Inputs -> Bool
isFabricOfType fabric { fabricProcess, product } =
    fabric == Maybe.withDefault product.fabric fabricProcess


encode : Inputs -> Encode.Value
encode inputs =
    Encode.object
        [ ( "airTransportRatio", inputs.airTransportRatio |> Maybe.map Split.encodeFloat |> Maybe.withDefault Encode.null )
        , ( "business", inputs.business |> Maybe.map Economics.encodeBusiness |> Maybe.withDefault Encode.null )
        , ( "countryDyeing", Country.encode inputs.countryDyeing )
        , ( "countryFabric", Country.encode inputs.countryFabric )
        , ( "countryMaking", Country.encode inputs.countryMaking )
        , ( "disabledSteps", Encode.list Label.encode inputs.disabledStages )
        , ( "dyeingProcessType", inputs.dyeingProcessType |> Maybe.map Dyeing.encode |> Maybe.withDefault Encode.null )
        , ( "fabricProcess", inputs.fabricProcess |> Maybe.map Fabric.encode |> Maybe.withDefault Encode.null )
        , ( "fading", inputs.fading |> Maybe.map Encode.bool |> Maybe.withDefault Encode.null )
        , ( "makingComplexity", inputs.makingComplexity |> Maybe.map (MakingComplexity.toString >> Encode.string) |> Maybe.withDefault Encode.null )
        , ( "makingDeadStock", inputs.makingDeadStock |> Maybe.map Split.encodeFloat |> Maybe.withDefault Encode.null )
        , ( "makingWaste", inputs.makingWaste |> Maybe.map Split.encodeFloat |> Maybe.withDefault Encode.null )
        , ( "mass", Encode.float (Mass.inKilograms inputs.mass) )
        , ( "materials", Encode.list encodeMaterialInput inputs.materials )
        , ( "numberOfReferences", inputs.numberOfReferences |> Maybe.map Encode.int |> Maybe.withDefault Encode.null )
        , ( "physicalDurability", inputs.physicalDurability |> Maybe.map Unit.encodePhysicalDurability |> Maybe.withDefault Encode.null )
        , ( "price", inputs.price |> Maybe.map Economics.encodePrice |> Maybe.withDefault Encode.null )
        , ( "printing", inputs.printing |> Maybe.map Printing.encode |> Maybe.withDefault Encode.null )
        , ( "product", Product.encode inputs.product )
        , ( "surfaceMass", inputs.surfaceMass |> Maybe.map Unit.encodeSurfaceMass |> Maybe.withDefault Encode.null )
        , ( "trims", Encode.list Component.encodeItem inputs.trims )
        , ( "upcycled", Encode.bool inputs.upcycled )
        , ( "yarnSize", inputs.yarnSize |> Maybe.map Unit.encodeYarnSize |> Maybe.withDefault Encode.null )
        ]


encodeMaterialInput : MaterialInput -> Encode.Value
encodeMaterialInput v =
    EU.optionalPropertiesObject
        [ ( "country", v.country |> Maybe.map (.code >> CountryCode.encode) )
        , ( "material", Material.encode v.material |> Just )
        , ( "share", Split.encodeFloat v.share |> Just )
        , ( "spinning", v.spinning |> Maybe.map Spinning.encode )
        ]
