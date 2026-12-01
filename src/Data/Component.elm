module Data.Component exposing
    ( Assembly
    , Component
    , Config
    , Custom
    , DataContainer
    , Element
    , EndOfLifeMaterialImpacts
    , ExpandedElement
    , ExpandedItem
    , ExpandedLocalizedProcess
    , ExpandedQuantifiedProcess
    , Id
    , Index
    , Item
    , LifeCycle
    , Packaging
    , ProductionItem(..)
    , Quantity
    , Query
    , Requirements
    , ResultedElement
    , Results(..)
    , Stage(..)
    , TargetElement
    , TargetItem
    , TransportOptions
    , addAssemblyOperation
    , addConsumption
    , addElement
    , addElementTransform
    , addItem
    , addOrSetProcess
    , applyDefaultOrigins
    , applyDurability
    , applyTransforms
    , assembledMass
    , compute
    , computeElementResults
    , computeImpacts
    , computeInitialAmount
    , computeItemResults
    , computePackagingImpacts
    , computeScoring
    , computeTransportDistance
    , computeTransportedMassImpacts
    , computeVolumeFromMass
    , consumption
    , createItem
    , decode
    , decodeItem
    , decodeListFromJsonString
    , decodeQuery
    , defaultDurability
    , defaultTransportOptions
    , elementMassShare
    , elementTransforms
    , emptyAssembly
    , emptyComponent
    , emptyLifeCycle
    , emptyQuery
    , emptyResults
    , encodeApiResponse
    , encodeBase64Query
    , encodeId
    , encodeItem
    , encodeLifeCycle
    , encodeQuery
    , expandAssembly
    , expandConsumptions
    , expandElements
    , expandItems
    , expandPackagings
    , extractAmount
    , extractComplementsImpacts
    , extractImpacts
    , extractItems
    , extractMass
    , extractStage
    , extractUnitMass
    , finalElementAmount
    , findById
    , getAssemblyOperations
    , getAvailableDistributionProcesses
    , getConsumptions
    , getDeadstocks
    , getDistributionProcessId
    , getDocLink
    , getEndOfLifeDetailedImpacts
    , getEndOfLifeSectorCollectionRate
    , getEndOfLifeTotalMass
    , getFinalElementCountry
    , getPackagingProcessId
    , getTotalImpacts
    , getTransportCooling
    , idFromString
    , idToString
    , isEmpty
    , itemToComponent
    , itemToString
    , itemsToString
    , loadEnergyMixes
    , mapItems
    , nonLocalizedExpandedProcess
    , nonLocalizedProcess
    , packaging
    , parseBase64Query
    , parseConfig
    , productionItemToLabel
    , quantityFromInt
    , quantityToInt
    , queryToString
    , removeAssemblyOperation
    , removeConsumption
    , removeElement
    , removeElementTransform
    , removePackaging
    , setElementMaterial
    , setQueryItems
    , setTransportByAir
    , setTransportCooling
    , stagesImpacts
    , sumLifeCycleImpacts
    , targetElementToString
    , toSearchableString
    , transformListToString
    , tryMapItems
    , updateAssemblyCountry
    , updateConsumptionAmount
    , updateDistribution
    , updateDurability
    , updateElementAmount
    , updateElementMaterialCountry
    , updateElementTransformCountry
    , updateItem
    , updateItemCustomName
    , updatePackagingAmount
    , updateProduct
    , updateRecyclable
    , useProcessAmount
    , validateItem
    , validateQuery
    )

import Base64
import Data.Common.DecodeUtils as DU
import Data.Common.EncodeUtils as EU
import Data.Complement as Complement exposing (ComplementsImpacts, ComplementsResultsImpacts)
import Data.Component.Amount as Amount exposing (Amount)
import Data.Component.Config as Config exposing (EndOfLifeStrategies, EndOfLifeStrategy)
import Data.Component.Consumption as Consumption exposing (Consumption)
import Data.Component.ProductCategory as ProductCategory exposing (ProductCategory)
import Data.Country as Country exposing (Country)
import Data.Country.Code as CountryCode
import Data.Format as DataFormat
import Data.Impact as Impact exposing (Impact)
import Data.Impact.Definition as Definition exposing (Definitions, Trigram)
import Data.ImpactSet as ImpactSet exposing (Impacts)
import Data.Process as Process exposing (Process)
import Data.Process.Category as Category exposing (Category, MaterialDict)
import Data.Scoring as Scoring exposing (Scoring)
import Data.Sector as Sector exposing (Sector)
import Data.Split as Split exposing (Split)
import Data.Stages exposing (Stages)
import Data.Transport as Transport exposing (Transport)
import Data.Unit as Unit exposing (QuantityVariationRatio)
import Data.Uuid as Uuid exposing (Uuid)
import Dict.Any as AnyDict
import Energy
import Json.Decode as Decode exposing (Decoder)
import Json.Decode.Extra as DE
import Json.Decode.Pipeline as Decode
import Json.Encode as Encode
import List.Extra as LE
import Mass exposing (Mass)
import Quantity
import Result.Extra as RE
import Url.Parser as Parser exposing (Parser)
import Volume exposing (Volume)


type Id
    = Id Uuid


{-| A Component is a named collection of elements
-}
type alias Component =
    { comment : Maybe String
    , elements : List Element
    , id : Maybe Id
    , name : String
    , published : Bool
    , sectors : List Sector
    }


{-| Proxified for convenience
-}
type alias Config =
    Config.Config


type alias EnergyMixes =
    { elec : Process
    , heat : Process
    }


type alias Query =
    { assembly : Assembly
    , consumptions : Maybe (List Consumption)
    , distribution : Maybe Process.Id

    -- Note: component durability is experimental, future work may eventually be needed to
    -- reuse existing mechanics and handle holistic durability like it's implemented for textile,
    -- though it's still an ongoing discussion and we need to move forward and iterate.
    , durability : Maybe Unit.Ratio

    -- FIXME: Rename to composition? or production?
    , items : List Item
    , packagings : List Packaging
    , product : Maybe ProductCategory.Id

    -- FIXME: this should be Maybe Bool so we could have a product category default value
    , recyclable : Bool
    , transportOptions : TransportOptions
    }


{-| Assembly step query, composed of an optional localization and successive
transformations operated on the output mass of the production stage.

`operations` is `Nothing` when unspecified (product category default applies),
`Just []` when explicitly empty, and `Just [id, …]` when explicitly set.

-}
type alias Assembly =
    { country : Maybe CountryCode.Code
    , operations : Maybe (List Process.Id)
    }


{-| Errors related to distribution process handling and availability
-}
type DistributionProcessError
    = DistributionGenericError String
    | DistributionNothingAvailable


{-| A compact reference to a component, a quantity of it, a production localization
and optional overrides, typically used for queries
-}
type alias Item =
    { custom : Maybe Custom
    , id : Maybe Id
    , quantity : Quantity
    , unitMass : Maybe Mass
    }


type alias ExpandedItem =
    { component : Component
    , elements : List ExpandedElement
    , quantity : Quantity
    }


{-| FIXME: find a better name for this type

This is used to represent a custom/altered component, which is a component that is not part of the database.
It is also used to override the component name in the production tbale as well as the elements and quantity.

-}
type alias Custom =
    { elements : List Element
    , name : Maybe String
    }


{-| A Db-like interface holding components and processes
-}
type alias DataContainer db =
    { db
        | components : List Component
        , countries : List Country
        , definitions : Definitions
        , distances : Transport.Distances
        , processes : List Process
        , products : List ProductCategory
    }


{-| A compact representation of an amount of material and optional transformations of it
-}
type alias Element =
    { amount : Amount
    , material : LocalizedProcess
    , transforms : List LocalizedProcess
    }


{-| A full representation of an amount of material and optional transformations of it

Note: the `country` field is propagated from the parent component item, for convenience

-}
type alias ExpandedElement =
    { amount : Amount
    , material : ExpandedLocalizedProcess
    , transforms : List ExpandedLocalizedProcess
    }


type alias Index =
    Int


{-| A process id with an optional country
-}
type alias LocalizedProcess =
    { country : Maybe CountryCode.Code
    , id : Process.Id
    }


{-| A full process with an optional country
-}
type alias ExpandedLocalizedProcess =
    { country : Maybe Country
    , process : Process
    }


{-| The type of item to add at the production stage of the life cycle: either an existing Component
or a raw material Process (which is turned into a custom component).
-}
type ProductionItem
    = ComponentItem Component
    | MaterialItem Process


{-| Packaging process id and a quantity of its unit
-}
type Packaging
    = Packaging QuantifiedProcess


{-| A generic compact representation of a process and an amount of it.
This is used by `Packaging`.
-}
type alias QuantifiedProcess =
    { amount : Amount
    , processId : Process.Id
    }


{-| An expanded representation of a process and an amount of it.
This is used by resolved consumptions and packagings.
-}
type alias ExpandedQuantifiedProcess =
    { amount : Amount
    , process : Process
    }


{-| An expanded element, its results, and the parent item quantity
-}
type alias ResultedElement =
    ( Quantity, ExpandedElement, Results )


{-| Index of an item element and associated source component
-}
type alias TargetElement =
    ( TargetItem, Index )


{-| Index of an item and associated source component
-}
type alias TargetItem =
    ( Component, Index )


{-| A number of components
-}
type Quantity
    = Quantity Int


type alias TransportOptions =
    { byAir : Split
    , cooling : Maybe Bool
    }


{-| A data structure exposing detailed impacts at the end of life stage of the lifeCycle
-}
type alias DetailedEndOfLifeImpacts =
    MaterialDict EndOfLifeMaterialImpacts


type alias DistributionResults =
    { impacts : Impacts
    , process : Maybe Process
    , volume : Volume
    }


type alias EndOfLifeMaterialImpacts =
    { collected : ( Mass, EndOfLifeStrategies )
    , nonCollected : ( Mass, EndOfLifeStrategies )
    }


{-| Lifecycle impacts
-}
type alias LifeCycle =
    { assembly : Results
    , distribution : DistributionResults
    , endOfLife : Impacts
    , packaging : List Impacts
    , productMass : Mass
    , production : Results
    , transports : LifeCycleTransport
    , use : List Impacts
    }


type alias LifeCycleTransport =
    -- TODO: rename to TransportsDetails?
    { toAssembly : Transport
    , toDistribution : Transport
    }


{-| A nested data structure carrying the impacts and mass resulting from a computation
-}
type Results
    = Results
        { amount : Amount
        , complementsImpacts : ComplementsResultsImpacts
        , impacts : Impacts
        , items : List Results
        , label : Maybe String
        , mass : Mass
        , materialType : Maybe Category.Material
        , quantity : Int
        , stage : Maybe Stage
        }


{-| Lifecycle stage. Note: End of life stage is handled separately.
-}
type Stage
    = AssemblyStage
    | MaterialStage
    | TransformStage
    | TransportStage


type alias Requirements db =
    { config : Config
    , db : DataContainer db
    , sector : Sector
    }


{-| Add a new assembly operation process to a query.
-}
addAssemblyOperation : Requirements db -> Process -> Query -> Query
addAssemblyOperation requirements process ({ assembly } as query) =
    { query
        | assembly =
            { assembly
                | operations = Just (getAssemblyOperations requirements query ++ [ process.id ])
            }
    }


addConsumption : Requirements db -> Process -> Query -> Query
addConsumption requirements process query =
    { query
        | consumptions =
            Just (getConsumptions requirements query ++ [ Consumption.fromProcess process ])
    }


applyDeadstockQtyVariation : Requirements db -> Query -> Mass -> Mass
applyDeadstockQtyVariation requirements query mass =
    mass |> Unit.applyQtyVariationRatioToMass (deadstockQtyVariation requirements query)


applyDeadstockToProductMass : Requirements db -> Query -> LifeCycle -> LifeCycle
applyDeadstockToProductMass requirements query ({ productMass } as lifeCycle) =
    { lifeCycle
        | productMass =
            productMass |> applyDeadstockQtyVariation requirements query
    }


{-| Add a new element, defined by a required material process, to an item.
-}
addElement : TargetItem -> Process -> List Item -> Result String (List Item)
addElement targetItem material items =
    if not <| List.member Category.Material material.categories then
        Err "L'ajout d'un élément ne peut se faire qu'à partir d'un procédé matière"

    else
        items
            |> updateItemCustom targetItem
                (\custom ->
                    { custom
                        | elements =
                            custom.elements
                                ++ [ { amount = Amount.fromFloat 1
                                     , material = { country = Process.getDefaultOrigin material, id = material.id }
                                     , transforms = []
                                     }
                                   ]
                        , name =
                            -- Only seed the custom name from raw material process when it's the first element of
                            -- a *still unnamed* custom
                            case ( custom.name, custom.elements ) of
                                ( Nothing, [] ) ->
                                    material.displayName

                                _ ->
                                    custom.name
                    }
                )
            |> Ok


addElementTransform : TargetElement -> Maybe CountryCode.Code -> Process -> List Item -> Result String (List Item)
addElementTransform targetElement maybeCountry transform items =
    if not <| List.member Category.Transform transform.categories then
        Err "Seuls les procédés de catégorie `transformation` sont mobilisables comme procédés de transformation"

    else
        items
            |> updateElement targetElement
                (\el -> { el | transforms = el.transforms ++ [ { country = maybeCountry, id = transform.id } ] })
            |> Ok


addItem : Maybe Id -> List Item -> List Item
addItem maybeId items =
    items ++ [ createItem maybeId ]


addOrSetProcess : DataContainer db -> Category -> TargetItem -> Maybe Index -> Process -> List Item -> Result String (List Item)
addOrSetProcess db category targetItem maybeElementIndex process items =
    case ( category, maybeElementIndex ) of
        ( Category.Material, Just elementIndex ) ->
            items |> setElementMaterial db ( targetItem, elementIndex ) process

        ( Category.Material, Nothing ) ->
            items |> addElement targetItem process

        ( Category.Transform, Just elementIndex ) ->
            let
                maybeCountry =
                    items |> getTransformDefaultCountry targetItem maybeElementIndex
            in
            items |> addElementTransform ( targetItem, elementIndex ) maybeCountry process

        ( Category.Transform, Nothing ) ->
            Err "Un procédé de transformation ne peut être ajouté qu'à un élément existant"

        _ ->
            Err <| "Catégorie de procédé non supportée\u{00A0}: " ++ Category.toLabel category


{-| Add two results together
-}
addResults : Results -> Results -> Results
addResults (Results results) (Results acc) =
    Results
        { acc
            | complementsImpacts = Complement.sumComplementsResultsImpacts [ results.complementsImpacts, acc.complementsImpacts ]
            , impacts = ImpactSet.sumImpacts [ results.impacts, acc.impacts ]
            , items = Results results :: acc.items
            , mass = Quantity.sum [ results.mass, acc.mass ]
            , stage = Nothing
        }


amountProcessToString : Amount -> Process -> String
amountProcessToString amount process =
    DataFormat.float 5 (Amount.toFloat amount)
        ++ Process.unitToString process.unit
        ++ " "
        ++ Process.getDisplayName process


{-| Sequencially apply assembly processes to existing Results initialized from product mass.

Notes:

  - Energy mixes are resolved from the assembly country when set, else from config defaults.
  - No transport is applied between operations.

-}
applyAssemblyOperations : Requirements db -> Maybe CountryCode.Code -> List Process -> Results -> Result String Results
applyAssemblyOperations requirements maybeAssemblyCountry processes initialResults =
    processes
        |> validateAssemblyProcessesUnit
        |> Result.andThen
            (\() ->
                requirements.db.countries
                    |> Country.resolveMaybe maybeAssemblyCountry
                    |> Result.andThen
                        (loadEnergyMixes requirements.config
                            >> Result.andThen
                                (\mixes ->
                                    List.foldl
                                        (\process -> Result.map (applyProcessStep AssemblyStage process mixes))
                                        (Ok initialResults)
                                        processes
                                )
                        )
            )


applyComplementsResultsImpacts : Amount -> Impacts -> ComplementsImpacts -> ComplementsResultsImpacts
applyComplementsResultsImpacts amount impacts =
    Complement.mapComplements
        (Maybe.map
            (\complement ->
                impacts
                    |> Complement.applyComplementsToImpacts complement
                    |> ImpactSet.multiplyBy (Amount.toFloat amount)
            )
        )


{-| Fill unset element countries from each process default origin when known
-}
applyDefaultOrigins : List Process -> Component -> Component
applyDefaultOrigins processes component =
    let
        applyLocalizedProcess ({ country, id } as localizedProcess) =
            case country of
                Just _ ->
                    localizedProcess

                Nothing ->
                    { localizedProcess
                        | country =
                            processes
                                |> Process.findById id
                                |> Result.map Process.getDefaultOrigin
                                |> Result.withDefault Nothing
                    }
    in
    { component
        | elements =
            component.elements
                |> List.map
                    (\({ material, transforms } as element) ->
                        { element
                            | material = applyLocalizedProcess material
                            , transforms = List.map applyLocalizedProcess transforms
                        }
                    )
    }


applyDurability : Maybe Unit.Ratio -> LifeCycle -> Impacts
applyDurability maybeDurability =
    sumLifeCycleImpacts
        >> applyDurabilityToImpacts maybeDurability


applyDurabilityToComplements : Maybe Unit.Ratio -> ComplementsResultsImpacts -> ComplementsResultsImpacts
applyDurabilityToComplements maybeDurability complements =
    case maybeDurability of
        Just durability ->
            complements
                |> Complement.mapComplements (Maybe.map (ImpactSet.divideBy (Unit.ratioToFloat durability)))

        Nothing ->
            complements


applyDurabilityToImpact : Maybe Unit.Ratio -> Impact -> Impact
applyDurabilityToImpact maybeDurability impact =
    case maybeDurability of
        Just durability ->
            impact |> Quantity.divideBy (Unit.ratioToFloat durability)

        Nothing ->
            impact


applyDurabilityToImpacts : Maybe Unit.Ratio -> Impacts -> Impacts
applyDurabilityToImpacts maybeDurability impacts =
    case maybeDurability of
        Just durability ->
            impacts |> ImpactSet.divideBy (Unit.ratioToFloat durability)

        Nothing ->
            impacts


{-| Apply a process step to a results, computing its impacts and updating the results accordingly
-}
applyProcessStep : Stage -> Process -> EnergyMixes -> Results -> Results
applyProcessStep stage process { elec, heat } (Results { amount, label, impacts, items, mass, complementsImpacts }) =
    let
        stepImpacts =
            [ process.impacts
            , elec.impacts |> ImpactSet.multiplyBy (Energy.inKilowattHours process.elec)
            , heat.impacts |> ImpactSet.multiplyBy (Energy.inMegajoules process.heat)
            ]
                |> ImpactSet.sumImpacts
                -- Note: impacts are always computed from input amount
                |> ImpactSet.multiplyBy (Amount.toFloat amount)

        outputAmount =
            amount |> Amount.multiplyBy (Unit.qtyVariationRatioToFloat process.qtyVariationRatio)

        outputMass =
            mass |> Unit.applyQtyVariationRatioToMass process.qtyVariationRatio
    in
    Results
        { amount = outputAmount
        , complementsImpacts = complementsImpacts
        , impacts = ImpactSet.sumImpacts [ stepImpacts, impacts ]
        , items =
            items
                ++ [ Results
                        { amount = outputAmount
                        , complementsImpacts = Complement.emptyComplementsResultsImpacts
                        , impacts = stepImpacts
                        , items = []
                        , label = Just <| Process.getDisplayName process
                        , mass = outputMass
                        , materialType = Nothing
                        , quantity = 1
                        , stage = Just stage
                        }
                   ]
        , label = label
        , mass = outputMass
        , materialType = Nothing
        , quantity = 1
        , stage = Nothing
        }


{-| Sequencially apply transforms to existing Results (typically, from material ones).

Transported mass impacts and energy mixes use ones are computed at the transform step level: each step can optionally
specify a country to use its electricity/heat mixes, or fallback to config defaults when absent.

-}
applyTransforms : Requirements db -> TransportOptions -> Maybe Country -> Process.Unit -> List ExpandedLocalizedProcess -> Results -> Result String Results
applyTransforms requirements transportOptions initialCountry unit transforms materialResults =
    validateTransformProcessesUnit unit transforms
        |> Result.andThen
            (RE.foldlWhileOk
                (\{ country, process } ( previousCountry, results ) ->
                    loadEnergyMixes requirements.config country
                        |> Result.andThen
                            (\mixes ->
                                results
                                    |> applyTransportedMassImpacts requirements
                                        -- no intermediary transport to transformation can ever feature air transport
                                        { transportOptions | byAir = Split.zero }
                                        (extractMass results)
                                        previousCountry
                                        country
                                    |> Result.map (\results_ -> ( country, applyProcessStep TransformStage process mixes results_ ))
                            )
                )
                ( initialCountry, materialResults )
            )
        |> Result.map Tuple.second


{-| Add transport impacts for a mass and two optional countries to a results, falling back to transport config
defaults when both are unknown.
-}
applyTransportedMassImpacts : Requirements db -> TransportOptions -> Mass -> Maybe Country -> Maybe Country -> Results -> Result String Results
applyTransportedMassImpacts requirements transportOptions mass maybeFrom maybeTo (Results results) =
    computeTransportedMassImpacts requirements transportOptions maybeFrom maybeTo mass
        |> Result.map
            (\transport ->
                Results
                    { results
                        | impacts = ImpactSet.sumImpacts [ results.impacts, transport.impacts ]
                        , items =
                            results.items
                                ++ [ Results
                                        { amount = results.amount
                                        , complementsImpacts = Complement.emptyComplementsResultsImpacts
                                        , impacts = transport.impacts
                                        , items = []
                                        , label = Just "Transport"
                                        , mass = mass
                                        , materialType = Nothing
                                        , quantity = 1
                                        , stage = Just TransportStage
                                        }
                                   ]
                    }
            )


{-| Computes the final product mass once assembly losses and dead stock are applied
-}
assembledMass : Requirements db -> Query -> Mass -> Mass
assembledMass requirements query mass =
    query
        |> getAssemblyOperations requirements
        |> expandAssembly requirements.db.processes
        |> Result.map (List.foldl (.qtyVariationRatio >> Unit.applyQtyVariationRatioToMass) mass)
        |> Result.withDefault mass
        |> applyDeadstockQtyVariation requirements query


assemblyResultsFromMass : Mass -> Results
assemblyResultsFromMass mass =
    Results
        { amount = mass |> Mass.inKilograms |> Amount.fromFloat
        , complementsImpacts = Complement.emptyComplementsResultsImpacts
        , impacts = ImpactSet.empty
        , items = []
        , label = Just "Assembly"
        , mass = mass
        , materialType = Nothing
        , quantity = 1
        , stage = Nothing
        }


complementPoints : ComplementsResultsImpacts -> Impact
complementPoints =
    Complement.mergeComplementsResultsImpacts
        >> ImpactSet.getImpact Definition.Ecs


{-| Create a component from a custom definition
-}
componentFromCustom : Maybe Component -> Maybe Custom -> Component
componentFromCustom maybeComponent maybeCustom =
    let
        component =
            maybeComponent |> Maybe.withDefault emptyComponent
    in
    case maybeCustom of
        Just { elements, name } ->
            { component
                | elements = elements
                , name = name |> Maybe.withDefault component.name
            }

        Nothing ->
            component


{-| Computes a `LifeCycle` from a `Query`.
-}
compute : Requirements db -> Query -> Result String LifeCycle
compute requirements query =
    getQueryQtyVariations requirements query
        |> Result.andThen
            (\queryQtyVariations ->
                query.items
                    |> List.map (computeItemResults requirements query.transportOptions queryQtyVariations)
                    |> RE.combine
                    |> Result.map (List.foldr addResults emptyResults)
                    |> Result.map (\(Results results) -> { emptyLifeCycle | production = Results { results | label = Just "Production" } })
                    |> Result.andThen (computeAssemblyImpacts requirements query)
                    |> Result.map (applyDeadstockToProductMass requirements query)
                    |> Result.andThen (computePackagingImpacts requirements query)
                    |> Result.andThen (computeDistributionImpacts requirements query)
                    |> Result.map (computeEndOfLifeResults requirements query)
                    |> Result.andThen (computeTransports requirements query)
                    |> Result.andThen (computeUseImpacts requirements query)
            )


{-| Compute assembly stage impacts. `productMass` is the mass leaving assembly, before dead stock.
-}
computeAssemblyImpacts : Requirements db -> Query -> LifeCycle -> Result String LifeCycle
computeAssemblyImpacts requirements ({ assembly } as query) lifeCycle =
    let
        productionMass =
            extractMass lifeCycle.production

        assemblyOperations =
            getAssemblyOperations requirements query
    in
    if List.isEmpty assemblyOperations then
        Ok
            { lifeCycle
                | assembly = emptyResults
                , productMass = productionMass
            }

    else
        assemblyOperations
            |> expandAssembly requirements.db.processes
            |> Result.andThen
                (\expandedProcesses ->
                    assemblyResultsFromMass productionMass
                        |> applyAssemblyOperations requirements assembly.country expandedProcesses
                        |> Result.map
                            (\assemblyResults ->
                                { lifeCycle
                                    | assembly = assemblyResults
                                    , productMass = extractMass assemblyResults
                                }
                            )
                )


computeVolumeFromMass : Mass -> Volume
computeVolumeFromMass =
    -- Note: for now, assume the volume in m3 is the same as the mass in kg/1000
    -- TODO: this is a temporary solution, we'll eventually need to get the proper volume per unit from the process
    Quantity.divideBy 1000
        >> Mass.inKilograms
        >> Volume.cubicMeters


consumption : Maybe Amount -> Process.Id -> Consumption
consumption amount processId =
    { amount = amount, processId = processId }


computeDistributionImpacts : Requirements db -> Query -> LifeCycle -> Result String LifeCycle
computeDistributionImpacts ({ config } as requirements) query ({ distribution, productMass } as lifeCycle) =
    let
        finalProductVolume =
            computeVolumeFromMass productMass
    in
    case getDistributionProcess requirements query of
        Err (DistributionGenericError errorMessage) ->
            Err errorMessage

        Err DistributionNothingAvailable ->
            -- No distribution processes are available for this sector, so no added impacts
            Ok { lifeCycle | distribution = { distribution | volume = finalProductVolume } }

        Ok process ->
            Ok
                { lifeCycle
                    | distribution =
                        { impacts =
                            process
                                |> Process.impactsPerUnit config.distribution.country
                                |> ImpactSet.multiplyBy (Volume.inCubicMeters finalProductVolume)
                        , process = Just process
                        , volume = finalProductVolume
                        }
                }


computeElementResults : Requirements db -> TransportOptions -> Element -> Result String Results
computeElementResults requirements transportOptions =
    expandElement requirements.db
        >> Result.andThen
            (\{ amount, material, transforms } ->
                amount
                    |> computeInitialAmount (List.map (.process >> .qtyVariationRatio) transforms)
                    |> Result.andThen
                        (\initialAmount ->
                            material.process
                                |> computeMaterialResults initialAmount
                                |> applyTransforms requirements
                                    -- pre-assembly transport cooling is always driven automatically by the material
                                    -- process, and bypasses any user-provided transportOptions.cooling option
                                    { transportOptions | cooling = Just (Process.isTransportedCooled material.process) }
                                    material.country
                                    material.process.unit
                                    transforms
                        )
            )


computeEndOfLifeResults : Requirements db -> Query -> LifeCycle -> LifeCycle
computeEndOfLifeResults requirements query lifeCycle =
    { lifeCycle
        | endOfLife =
            getEndOfLifeImpacts requirements query.recyclable lifeCycle
    }


{-| Compute an initially required amount from sequentially applied assembly and dead stock
quantity variation ratios.
-}
computeInitialAmount : List QuantityVariationRatio -> Amount -> Result String Amount
computeInitialAmount qtyVariationRatios amount =
    if List.member 0 (qtyVariationRatios |> List.map Unit.qtyVariationRatioToFloat) then
        Err "Un ratio de variation de quantité ne peut pas être de 0"

    else
        qtyVariationRatios
            |> List.foldr (Unit.qtyVariationRatioToFloat >> Amount.divideBy) amount
            |> Ok


{-| Compute a single component impact
-}
computeImpacts : Requirements db -> TransportOptions -> Component -> Result String Results
computeImpacts requirements transportOptions =
    .elements
        >> List.map (computeElementResults requirements transportOptions)
        >> RE.combine
        >> Result.map (List.foldr addResults emptyResults)


computeItemResults : Requirements db -> TransportOptions -> List QuantityVariationRatio -> Item -> Result String Results
computeItemResults requirements transportOptions qtyVariationRatios { custom, id, quantity, unitMass } =
    let
        component_ =
            case id of
                Just id_ ->
                    findById id_ requirements.db.components

                Nothing ->
                    Ok emptyComponent
    in
    component_
        |> Result.andThen
            (\component ->
                custom
                    |> customElements component
                    |> scaleElementsToUnitMass requirements.db unitMass
                    -- amount input is the *post-assembly* component amount; assembly losses increase
                    -- what must be produced *before* that stage, the same way transform losses do
                    |> Result.andThen
                        (List.map
                            (\element ->
                                element.amount
                                    |> computeInitialAmount qtyVariationRatios
                                    |> Result.map (\amount -> { element | amount = amount })
                            )
                            >> RE.combine
                        )
                    |> Result.andThen
                        (List.map (computeElementResults requirements transportOptions)
                            >> RE.combine
                        )
            )
        |> Result.map (List.foldr addResults emptyResults)
        |> Result.map
            (\(Results { complementsImpacts, impacts, mass, materialType, items }) ->
                Results
                    { amount = Amount.fromFloat 0
                    , complementsImpacts =
                        complementsImpacts
                            |> List.repeat (quantityToInt quantity)
                            |> Complement.sumComplementsResultsImpacts
                    , impacts =
                        impacts
                            |> List.repeat (quantityToInt quantity)
                            |> ImpactSet.sumImpacts
                    , items = items
                    , label =
                        case custom |> Maybe.andThen .name of
                            Just name ->
                                Just name

                            Nothing ->
                                component_
                                    |> Result.map (.name >> Just)
                                    |> Result.withDefault Nothing
                    , mass =
                        mass
                            |> List.repeat (quantityToInt quantity)
                            |> Quantity.sum
                    , materialType = materialType
                    , quantity = quantityToInt quantity
                    , stage = Nothing
                    }
            )


computeMaterialResults : Amount -> Process -> Results
computeMaterialResults amount process =
    let
        impacts =
            -- Note: materials impacts embed energy ones
            process.impacts
                |> ImpactSet.multiplyBy (Amount.toFloat amount)

        complementImpacts =
            process.metadata
                |> Maybe.andThen .complements
                |> Maybe.map (applyComplementsResultsImpacts amount ImpactSet.empty)
                |> Maybe.withDefault Complement.emptyComplementsResultsImpacts

        mass =
            massFromProcess amount process

        materialType =
            Process.getMaterialTypes process
                |> List.head
                |> Maybe.withDefault Category.OtherMaterial
                |> Just
    in
    -- global result
    Results
        { amount = amount
        , complementsImpacts = complementImpacts
        , impacts = impacts
        , items =
            [ -- material result
              Results
                { amount = amount
                , complementsImpacts = complementImpacts
                , impacts = impacts
                , items = []
                , label = Just <| Process.getDisplayName process
                , mass = mass
                , materialType = materialType
                , quantity = 1
                , stage = Just MaterialStage
                }
            ]
        , label = Just <| "Element: " ++ Process.getDisplayName process
        , mass = mass
        , materialType = materialType
        , quantity = 1
        , stage = Nothing
        }


{-| Compute packaging impacts.

Note: packaging processes are fully aggregated and embed transports and energy impacts, hence why
we don't apply energy mixes or compute transports from their output mass here.

-}
computePackagingImpacts : Requirements db -> Query -> LifeCycle -> Result String LifeCycle
computePackagingImpacts { db } { packagings } lifeCycle =
    packagings
        |> expandPackagings db.processes
        |> Result.map
            (\expandedQuantifiedProcesses ->
                { lifeCycle
                    | packaging =
                        expandedQuantifiedProcesses
                            |> List.map
                                (\{ amount, process } ->
                                    process.impacts
                                        |> ImpactSet.multiplyBy (Amount.toFloat amount)
                                )
                }
            )


computeScoring : Definitions -> LifeCycle -> Scoring
computeScoring definitions lifeCycle =
    let
        ( totalImpacts, totalMass, complementImpacts ) =
            ( extractImpacts lifeCycle.production
            , lifeCycle.productMass
              -- New metadata complements should always be added and not substracted as before, that’s why we negate it
              -- here to stay compatible with the current implementations for Ecosystemic Services
            , extractComplementsImpacts lifeCycle.production
                |> Complement.mergeComplementsResultsImpacts
                |> ImpactSet.getImpact Definition.Ecs
            )
    in
    totalImpacts
        |> ImpactSet.divideBy (Mass.inKilograms totalMass)
        |> Scoring.compute definitions complementImpacts


computeShareImpacts : Mass -> EndOfLifeStrategy -> Impacts
computeShareImpacts mass { process, split } =
    process
        |> Maybe.map
            (.impacts
                >> ImpactSet.multiplyBy
                    (split
                        |> Split.applyToQuantity mass
                        |> Mass.inKilograms
                    )
            )
        |> Maybe.withDefault ImpactSet.empty


{-| This function is used to configure default distances according to desired options, most notably
cooling and air transport ratio.
-}
computeTransportDefaultDistance : TransportOptions -> Transport -> Transport
computeTransportDefaultDistance { byAir } defaultDistance =
    let
        -- default road transport to hub must be doubled when no distance could be determined
        -- @see https://github.com/MTES-MCT/ecobalyse/issues/2345
        road =
            defaultDistance.road |> Quantity.multiplyBy 2

        -- Full air transport, or full boat, no in-between for now
        ( air, sea ) =
            if byAir == Split.full then
                ( defaultDistance.air, Quantity.zero )

            else
                ( Quantity.zero, defaultDistance.sea )
    in
    { defaultDistance
        | air = air
        , road = road
        , sea = sea
    }


{-| Computes the transport distance between two countries, including the road distance to hub for each country.
Fallbacks to default config distances in case a country is not defined.

Notes:

  - this only computes the transport distances, not the impacts (as a transported mass would be required)
  - the distance to hub computation logic should eventually be backported to non-generic sectors

-}
computeTransportDistance : Requirements db -> Split -> Maybe Country -> Maybe Country -> Result String (Maybe Transport)
computeTransportDistance { config, db } airTransportRatio maybeFrom maybeTo =
    let
        { defaultDistance } =
            config.transports

        -- When a single country is known (departure or destination), sum its distance to hub and default
        -- road transport
        handleSingleKnownCountry country =
            { defaultDistance
                | road = Quantity.sum [ defaultDistance.road, country.distanceToHub ]
            }
                -- then handle air vs. sea transport
                |> (\transport ->
                        -- When no air transport ratio specified, reset the default air distance entirely
                        if airTransportRatio == Split.zero then
                            { transport | air = Quantity.zero }

                        else
                            -- otherwise, remove sea transport entirely as we can't accumulate plane+boat on a trip
                            { transport | sea = Quantity.zero, seaCooled = Quantity.zero }
                   )
                |> Just
    in
    case ( maybeFrom, maybeTo ) of
        -- only departure country is known
        ( Just from, Nothing ) ->
            Ok <| handleSingleKnownCountry from

        -- only destination country is known
        ( Nothing, Just to ) ->
            Ok <| handleSingleKnownCountry to

        -- both countries are known
        ( Just from, Just to ) ->
            db.distances
                |> Transport.getTransportBetween from to
                |> Result.map (Transport.applyTransportRatios airTransportRatio)
                |> Result.map
                    (\transport ->
                        { transport
                            | road =
                                if from == to then
                                    -- same country, add transport to hub once, ignore distance from transports.json
                                    from.distanceToHub

                                else
                                    -- different countries, add distances to hub at both ends
                                    Quantity.sum
                                        [ from.distanceToHub
                                        , transport.road
                                        , to.distanceToHub
                                        ]
                        }
                    )
                |> Result.map Just

        -- no countries are known; no distances returned
        ( Nothing, Nothing ) ->
            Ok Nothing


{-| Computes the transport distances and impacts from a transported mass.
-}
computeTransportedMassImpacts : Requirements db -> TransportOptions -> Maybe Country -> Maybe Country -> Mass -> Result String Transport
computeTransportedMassImpacts ({ config } as requirements) ({ byAir, cooling } as transportOptions) maybeFrom maybeTo mass =
    computeTransportDistance requirements byAir maybeFrom maybeTo
        -- Unknow distance: fallback to using default distances, adapted to desired options
        |> Result.map
            (config.transports.defaultDistance
                |> computeTransportDefaultDistance transportOptions
                |> Maybe.withDefault
            )
        -- remap cooled transportation modes if needed
        |> Result.map
            (if Maybe.withDefault False cooling then
                Transport.makeCooled

             else
                identity
            )
        -- compute resulting impacts
        |> Result.map (Transport.computeImpacts config.transports.modeProcesses mass)


{-| Computes transports impacts:

  - if we know the country of assembly, the summed impacts of transporting each component's elements to assembly,
    then the summed impacts of transporting the assembled product mass to distribution
  - if we don't know the country of assembly, the summed impacts of each component's elements transported using
    default unknown transport distances, then the assembled product mass to distribution

-}
computeTransports : Requirements db -> Query -> LifeCycle -> Result String LifeCycle
computeTransports ({ config, db } as requirements) ({ assembly, transportOptions } as query) lifeCycle =
    Result.map2
        (\resultedElements maybeAssemblyCountry ->
            let
                transportElements fn =
                    resultedElements
                        |> List.map fn
                        |> RE.combine
                        |> Result.map Transport.sum
            in
            if List.isEmpty query.items then
                case maybeAssemblyCountry of
                    Just _ ->
                        Err "Une liste de composants vide ne peut être assemblée"

                    Nothing ->
                        Ok { lifeCycle | transports = emptyLifeCycleTransports }

            else
                Result.map2
                    (\toAssembly toDistribution ->
                        { lifeCycle | transports = LifeCycleTransport toAssembly toDistribution }
                    )
                    -- toAssembly
                    (transportElements <|
                        \( quantity, expandedElement, elementResults ) ->
                            -- element masses are per unit; scale by the parent item quantity
                            extractMass elementResults
                                |> Quantity.multiplyBy (toFloat (quantityToInt quantity))
                                |> computeTransportedMassImpacts requirements
                                    -- Notes:
                                    --   - air transport is always disabled before assembly
                                    --   - cooling before assembly is automatic and driven by the material process
                                    { transportOptions
                                        | byAir = Split.zero
                                        , cooling = Just (Process.isTransportedCooled expandedElement.material.process)
                                    }
                                    (getFinalElementCountry expandedElement)
                                    maybeAssemblyCountry
                    )
                    -- toDistribution
                    (lifeCycle.productMass
                        |> computeTransportedMassImpacts requirements
                            { transportOptions | cooling = Just (getTransportCooling requirements query) }
                            maybeAssemblyCountry
                            (Just config.distribution.country)
                    )
        )
        (query.items |> expandItems db |> Result.andThen (getResultedElementList lifeCycle.production))
        (Country.resolveMaybe assembly.country db.countries)
        |> RE.join


computeUseImpacts : Requirements db -> Query -> LifeCycle -> Result String LifeCycle
computeUseImpacts ({ config, db } as requirements) query lifeCycle =
    getConsumptions requirements query
        |> expandConsumptions db.processes
        |> Result.map
            (\expandedQuantifiedProcesses ->
                { lifeCycle
                    | use =
                        expandedQuantifiedProcesses
                            |> List.map
                                (\{ amount, process } ->
                                    process
                                        |> Process.computeImpacts
                                            { elec = config.use.defaultElecProcess
                                            , heat = config.use.defaultHeatProcess
                                            }
                                        |> ImpactSet.multiplyBy
                                            (amount
                                                |> useProcessAmount lifeCycle process
                                                |> Amount.toFloat
                                            )
                                )
                }
            )


createItem : Maybe Id -> Item
createItem maybeId =
    { custom = Nothing
    , id = maybeId
    , quantity = quantityFromInt 1
    , unitMass = Nothing
    }


customElements : Component -> Maybe Custom -> List Element
customElements { elements } =
    Maybe.map .elements >> Maybe.withDefault elements


deadstockQtyVariation : Requirements db -> Query -> QuantityVariationRatio
deadstockQtyVariation requirements query =
    query
        |> getDeadstocks requirements
        |> Unit.wasteToQtyVariation


decode : Decoder Component
decode =
    Decode.succeed Component
        |> DU.strictOptional "comment" Decode.string
        |> Decode.required "elements" (Decode.list decodeElement)
        |> DU.strictOptional "id" (Decode.map Id Uuid.decoder)
        |> Decode.required "name" Decode.string
        -- If there is no published field provided, we’re reading the values from
        -- static files and by default, all components in the static files should
        -- be considered as published
        |> Decode.optional "published" Decode.bool True
        |> Decode.required "scopes"
            (Decode.list Sector.decode
                |> Decode.map
                    (\sectors ->
                        if List.isEmpty sectors then
                            -- Always ensure at least one sector is present
                            [ Sector.Generic Sector.Object ]

                        else
                            sectors
                    )
            )


decodeBase64Query : String -> Result String Query
decodeBase64Query =
    Base64.decode
        >> Result.andThen
            (Decode.decodeString (decodeQuery [])
                >> Result.mapError Decode.errorToString
            )


{-| Decodes and validates a consumption from a list of processes.
-}
decodeConsumption : List Process -> Decoder Consumption
decodeConsumption processes =
    if List.isEmpty processes then
        Consumption.decode

    else
        Consumption.decodeAndValidate processes


decodeCustom : Decoder Custom
decodeCustom =
    Decode.succeed Custom
        |> Decode.required "elements" (Decode.list decodeElement)
        |> DU.strictOptional "name" Decode.string


decodeElement : Decoder Element
decodeElement =
    Decode.succeed Element
        |> Decode.required "amount" Amount.decode
        |> Decode.required "material" decodeMaterial
        |> Decode.optional "transforms" decodeTransforms []


decodeLocalizedProcess : Decoder LocalizedProcess
decodeLocalizedProcess =
    Decode.succeed (\country id -> { country = country, id = id })
        |> DU.strictOptional "country" CountryCode.decode
        |> Decode.required "id" Process.decodeId


decodeMaterial : Decoder LocalizedProcess
decodeMaterial =
    Decode.oneOf
        [ decodeLocalizedProcess

        -- Backward-compatible decoder for materials when they were just process ids
        , Process.decodeId |> Decode.map nonLocalizedProcess
        ]


decodePackaging : Decoder Packaging
decodePackaging =
    decodeQuantifiedProcess
        |> Decode.map Packaging


decodeQuantifiedProcess : Decoder QuantifiedProcess
decodeQuantifiedProcess =
    Decode.succeed QuantifiedProcess
        |> Decode.required "amount" Amount.decode
        |> Decode.required "processId" Process.decodeId


decodeTransforms : Decoder (List LocalizedProcess)
decodeTransforms =
    Decode.oneOf
        [ Decode.list decodeLocalizedProcess

        -- Backward-compatible decoder for transforms when they were just process ids
        , Decode.list (Process.decodeId |> Decode.map nonLocalizedProcess)
        ]


decodeUnitMass : Decoder Mass
decodeUnitMass =
    Decode.float
        |> Decode.andThen
            (\kilograms ->
                if kilograms > 0 then
                    Decode.succeed (Mass.kilograms kilograms)

                else
                    Decode.fail "La masse unitaire doit être strictement positive"
            )


decodeItem : Decoder Item
decodeItem =
    Decode.succeed Item
        |> Decode.custom decodeItemCustom
        |> DU.strictOptional "id" (Decode.map Id Uuid.decoder)
        |> Decode.required "quantity" decodeQuantity
        |> DU.strictOptional "unitMass" decodeUnitMass


decodeItemCustom : Decoder (Maybe Custom)
decodeItemCustom =
    -- Test and validate nested `custom` legacy prop for backward
    -- compatibility (saved bookmarks, admin, previous api calls, etc)
    DE.optionalField "custom" decodeCustom
        |> Decode.andThen
            (\maybeNested ->
                case maybeNested of
                    Just custom ->
                        Decode.succeed (Just custom)

                    Nothing ->
                        -- Test for flat form: `elements` on the item itself
                        -- Note: decodeCustom needs the *whole* object
                        DE.optionalField "elements" Decode.value
                            |> Decode.andThen
                                (\maybeElements ->
                                    case maybeElements of
                                        Just _ ->
                                            Decode.map Just decodeCustom

                                        -- Regular item: no custom prop, nothing to decode
                                        Nothing ->
                                            Decode.succeed Nothing
                                )
            )


decodeList : Decoder (List Component)
decodeList =
    Decode.list decode


decodeListFromJsonString : String -> Result String (List Component)
decodeListFromJsonString =
    Decode.decodeString decodeList
        >> Result.mapError Decode.errorToString


decodeQuantity : Decoder Quantity
decodeQuantity =
    Decode.int
        |> Decode.andThen
            (\int ->
                if int < 1 then
                    Decode.fail "La quantité doit être un nombre entier positif"

                else
                    Decode.succeed int
            )
        |> Decode.map Quantity


decodeQuery : List Process -> Decoder Query
decodeQuery processes =
    decodeAssembly
        |> Decode.andThen
            (\assembly ->
                Decode.succeed (Query assembly)
                    |> DU.strictOptional "consumptions" (Decode.list (decodeConsumption processes))
                    |> DU.strictOptional "distribution" Process.decodeId
                    |> DU.strictOptional "durability" Unit.decodeRatio
                    |> Decode.required "components" (Decode.list decodeItem)
                    |> Decode.optional "packagings" (Decode.list decodePackaging) []
                    |> DU.strictOptional "product" ProductCategory.decodeId
                    |> Decode.optional "recyclable" Decode.bool True
                    |> Decode.optional "transportOptions" decodeTransportOptions defaultTransportOptions
            )


{-| Assembly field decoder
-}
decodeAssembly : Decoder Assembly
decodeAssembly =
    Decode.oneOf
        [ Decode.field "assembly"
            (Decode.succeed Assembly
                |> DU.strictOptional "country" CountryCode.decode
                |> DU.strictOptional "operations" (Decode.list Process.decodeId)
            )
        , Decode.field "assemblyCountry" CountryCode.decode
            |> Decode.map (\country -> { emptyAssembly | country = Just country })
        , Decode.succeed emptyAssembly
        ]


decodeTransportOptions : Decoder TransportOptions
decodeTransportOptions =
    Decode.succeed TransportOptions
        |> Decode.optional "byAir" Split.decodePercent Split.zero
        |> DU.strictOptional "cooling" Decode.bool


defaultDurability : Unit.Ratio
defaultDurability =
    Unit.ratio 1


defaultTransportOptions : TransportOptions
defaultTransportOptions =
    { byAir = Split.zero
    , cooling = Nothing
    }


{-| Share of an element's mass in a component's unit mass.

When the unit mass is 0, the share is 0.

-}
elementMassShare : Mass -> Mass -> Split
elementMassShare elementMass unitMass =
    if unitMass == Quantity.zero then
        Split.zero

    else
        Mass.inKilograms elementMass
            / Mass.inKilograms unitMass
            |> clamp 0 1
            |> Split.fromFloat
            |> Result.withDefault Split.zero


elementToString : List Process -> Element -> Result String String
elementToString processes element =
    processes
        |> Process.findById element.material.id
        |> Result.map (amountProcessToString element.amount)


elementTransforms : TargetElement -> List Item -> List Process.Id
elementTransforms ( targetItem, elementIndex ) =
    itemElements targetItem
        >> LE.getAt elementIndex
        >> Maybe.map .transforms
        >> Maybe.map (List.map .id)
        >> Maybe.withDefault []


elementsToString : DataContainer db -> Component -> Result String String
elementsToString db component =
    component.elements
        |> RE.combineMap (elementToString db.processes)
        |> Result.map (String.join " | ")


emptyAssembly : Assembly
emptyAssembly =
    { country = Nothing
    , operations = Nothing
    }


emptyComponent : Component
emptyComponent =
    { comment = Nothing
    , elements = []
    , id = Nothing
    , name = ""
    , published = False
    , sectors = [ Sector.Generic Sector.Object ]
    }


emptyDistributionResults : DistributionResults
emptyDistributionResults =
    { impacts = ImpactSet.empty
    , process = Nothing
    , volume = Quantity.zero
    }


emptyLifeCycle : LifeCycle
emptyLifeCycle =
    { assembly = emptyResults
    , distribution = emptyDistributionResults
    , endOfLife = ImpactSet.empty
    , packaging = []
    , productMass = Quantity.zero
    , production = emptyResults
    , transports = emptyLifeCycleTransports
    , use = []
    }


emptyLifeCycleTransports : LifeCycleTransport
emptyLifeCycleTransports =
    { toAssembly = Transport.default ImpactSet.empty
    , toDistribution = Transport.default ImpactSet.empty
    }


emptyQuery : Query
emptyQuery =
    { assembly = emptyAssembly
    , consumptions = Nothing
    , distribution = Nothing
    , durability = Nothing
    , items = []
    , packagings = []
    , product = Nothing
    , recyclable = True
    , transportOptions = defaultTransportOptions
    }


emptyResults : Results
emptyResults =
    Results
        { amount = Amount.fromFloat 0
        , complementsImpacts = Complement.emptyComplementsResultsImpacts
        , impacts = ImpactSet.empty
        , items = []
        , label = Nothing
        , mass = Quantity.zero
        , materialType = Nothing
        , quantity = 1
        , stage = Nothing
        }


encodeBase64Query : Query -> String
encodeBase64Query =
    encodeQuery >> Encode.encode 0 >> Base64.encode


encodeElement : Element -> Encode.Value
encodeElement element =
    EU.optionalPropertiesObject
        [ ( "amount", Amount.encode element.amount |> Just )
        , ( "material", encodeLocalizedProcess element.material |> Just )
        , ( "transforms"
          , if List.isEmpty element.transforms then
                Nothing

            else
                Just (element.transforms |> Encode.list encodeTransform)
          )
        ]


encodeLocalizedProcess : LocalizedProcess -> Encode.Value
encodeLocalizedProcess localizedProcess =
    case localizedProcess.country of
        Just country ->
            Encode.object
                [ ( "country", CountryCode.encode country )
                , ( "id", Process.encodeId localizedProcess.id )
                ]

        Nothing ->
            Process.encodeId localizedProcess.id


encodePackaging : Packaging -> Encode.Value
encodePackaging (Packaging quantifiedProcess) =
    encodeQuantifiedProcess quantifiedProcess


encodeQuantifiedProcess : QuantifiedProcess -> Encode.Value
encodeQuantifiedProcess v =
    Encode.object
        [ ( "amount", v.amount |> Amount.toFloat |> Encode.float )
        , ( "processId", v.processId |> Process.encodeId )
        ]


encodeTransform : LocalizedProcess -> Encode.Value
encodeTransform transform =
    encodeLocalizedProcess transform


encodeApiComposition : Maybe Unit.Ratio -> Query -> LifeCycle -> Encode.Value
encodeApiComposition maybeDurability query lifeCycle =
    List.map2 (encodeApiCompositionItem maybeDurability)
        query.items
        (extractItems lifeCycle.production)
        |> Encode.list identity


encodeApiCompositionItem : Maybe Unit.Ratio -> Item -> Results -> Encode.Value
encodeApiCompositionItem maybeDurability item (Results results) =
    let
        impacts =
            getTotalImpacts (Results results)
                |> applyDurabilityToImpacts maybeDurability

        complements =
            results.complementsImpacts
                |> applyDurabilityToComplements maybeDurability
    in
    EU.optionalPropertiesObject
        [ ( "id", item.id |> Maybe.map encodeId )
        , ( "name", results.label |> Maybe.map Encode.string )
        , ( "quantity", results.quantity |> Encode.int |> Just )
        , ( "mass", results.mass |> Mass.inKilograms |> Encode.float |> Just )
        , ( "score"
          , complementPoints complements
                |> encodeApiScore (ImpactSet.getImpact Definition.Ecs impacts)
                |> Just
          )
        , ( "impacts", impacts |> ImpactSet.encodeExcept [ Definition.Ecs ] |> Just )
        , ( "complements"
          , complements
                |> Complement.encodeComplementsResultsAs Definition.Ecs
                |> Just
          )
        ]


encodeApiResponse : Definitions -> Query -> LifeCycle -> List ( String, Encode.Value )
encodeApiResponse definitions query lifeCycle =
    let
        lifeCycleImpacts =
            sumLifeCycleImpacts lifeCycle

        impacts =
            lifeCycleImpacts
                |> applyDurabilityToImpacts query.durability

        complements =
            extractComplementsImpacts lifeCycle.production
                |> applyDurabilityToComplements query.durability
    in
    [ ( "productMass"
      , lifeCycle.productMass
            |> Mass.inKilograms
            |> Encode.float
      )
    , ( "score"
      , complementPoints complements
            |> encodeApiScore (ImpactSet.getImpact Definition.Ecs impacts)
      )
    , ( "impacts", impacts |> ImpactSet.encodeExcept [ Definition.Ecs ] )
    , ( "complements", complements |> Complement.encodeComplementsResultsAs Definition.Ecs )
    , ( "subscores", lifeCycle |> encodeApiSubscores definitions query.durability lifeCycleImpacts )
    , ( "stages", lifeCycle |> encodeApiStages query.durability )
    , ( "composition", lifeCycle |> encodeApiComposition query.durability query )
    ]


encodeApiScore : Impact -> Impact -> Encode.Value
encodeApiScore ecs complements =
    Encode.object
        [ ( "ecs", Impact.encode ecs )
        , ( "complements", Impact.encode complements )
        ]


encodeApiStages : Maybe Unit.Ratio -> LifeCycle -> Encode.Value
encodeApiStages maybeDurability lifeCycle =
    let
        stages =
            stagesImpacts lifeCycle

        getEcs =
            Maybe.withDefault ImpactSet.empty
                >> applyDurabilityToImpacts maybeDurability
                >> ImpactSet.getImpact Definition.Ecs
                >> Impact.encode
    in
    Encode.object
        [ ( "materials", getEcs stages.materials )
        , ( "transform", getEcs stages.transform )
        , ( "assembly", getEcs stages.assembly )
        , ( "packaging", getEcs stages.packaging )
        , ( "transports", getEcs stages.transports )
        , ( "distribution", getEcs stages.distribution )
        , ( "usage", getEcs stages.usage )
        , ( "endOfLife", getEcs stages.endOfLife )
        ]


encodeApiSubscores : Definitions -> Maybe Unit.Ratio -> Impacts -> LifeCycle -> Encode.Value
encodeApiSubscores definitions maybeDurability lifeCycleImpacts lifeCycle =
    let
        areas =
            ImpactSet.toProtectionAreas definitions lifeCycleImpacts

        complements =
            extractComplementsImpacts lifeCycle.production
                |> Complement.mergeComplementsResultsImpacts
                |> ImpactSet.getImpact Definition.Ecs

        getEcs impact =
            impact
                |> applyDurabilityToImpact maybeDurability
                |> Impact.encode
    in
    Encode.object
        [ ( "biodiversity", getEcs areas.biodiversity )
        , ( "climate", getEcs areas.climate )
        , ( "health", getEcs areas.health )
        , ( "resources", getEcs areas.resources )
        , ( "complements", getEcs complements )
        ]


encodeId : Id -> Encode.Value
encodeId =
    idToString >> Encode.string


encodeItem : Item -> Encode.Value
encodeItem item =
    EU.optionalPropertiesObject
        ([ ( "id", item.id |> Maybe.map (idToString >> Encode.string) )
         , ( "quantity", item.quantity |> quantityToInt |> Encode.int |> Just )
         , ( "unitMass", item.unitMass |> Maybe.map (Mass.inKilograms >> Encode.float) )
         ]
            ++ (case item.custom of
                    Just custom ->
                        [ ( "name"
                          , custom.name
                                |> Maybe.map String.trim
                                |> Maybe.andThen
                                    (\name ->
                                        if name == "" then
                                            Nothing

                                        else
                                            Just name
                                    )
                                |> Maybe.map Encode.string
                          )
                        , ( "elements", custom.elements |> Encode.list encodeElement |> Just )
                        ]

                    Nothing ->
                        []
               )
        )


encodeLifeCycle : Maybe Trigram -> LifeCycle -> Encode.Value
encodeLifeCycle maybeTrigram lifeCycle =
    Encode.object
        [ ( "endOfLife"
          , case maybeTrigram of
                Just trigram ->
                    lifeCycle.endOfLife
                        |> ImpactSet.getImpact trigram
                        |> Impact.encode

                Nothing ->
                    ImpactSet.encode lifeCycle.endOfLife
          )
        , ( "distribution", encodeLifeCycleDistribution lifeCycle.distribution )
        , ( "production", encodeResults maybeTrigram lifeCycle.production )
        , ( "transport", encodeLifeCycleTransport lifeCycle.transports )
        , ( "use", Encode.list ImpactSet.encode lifeCycle.use )
        ]


encodeLifeCycleDistribution : DistributionResults -> Encode.Value
encodeLifeCycleDistribution distribution =
    EU.optionalPropertiesObject
        [ ( "impacts", distribution.impacts |> ImpactSet.encode |> Just )
        , ( "process", distribution.process |> Maybe.map (.id >> Process.encodeId) )
        , ( "volume", distribution.volume |> Volume.inCubicMeters |> Encode.float |> Just )
        ]


encodeLifeCycleTransport : LifeCycleTransport -> Encode.Value
encodeLifeCycleTransport v =
    Encode.object
        [ ( "toAssembly", Transport.encode v.toAssembly )
        , ( "toDistribution", Transport.encode v.toDistribution )
        ]


encodeQuery : Query -> Encode.Value
encodeQuery query =
    EU.optionalPropertiesObject
        [ ( "assembly"
          , if query.assembly == emptyAssembly then
                Nothing

            else
                encodeAssembly query.assembly |> Just
          )
        , ( "components", query.items |> Encode.list encodeItem |> Just )
        , ( "consumptions", query.consumptions |> Maybe.map (Encode.list Consumption.encode) )
        , ( "distribution", query.distribution |> Maybe.map Process.encodeId )
        , ( "durability", query.durability |> Maybe.map Unit.encodeRatio )
        , ( "packagings"
          , if List.isEmpty query.packagings then
                Nothing

            else
                query.packagings |> Encode.list encodePackaging |> Just
          )
        , ( "product", query.product |> Maybe.map ProductCategory.encodeId )
        , ( "recyclable", query.recyclable |> Encode.bool |> Just )
        , ( "transportOptions", encodeTransportOptions query.transportOptions )
        ]


encodeAssembly : Assembly -> Encode.Value
encodeAssembly assembly =
    if assembly == emptyAssembly then
        Encode.null

    else
        EU.optionalPropertiesObject
            [ ( "country", assembly.country |> Maybe.map CountryCode.encode )
            , ( "operations", assembly.operations |> Maybe.map (Encode.list Process.encodeId) )
            ]


encodeComplementsResultsImpacts : Maybe Trigram -> ComplementsResultsImpacts -> Encode.Value
encodeComplementsResultsImpacts maybeTrigram complementsResultsImpacts =
    let
        encodeComplement complement =
            case maybeTrigram of
                Just trigram ->
                    complement
                        |> ImpactSet.getImpact trigram
                        |> Impact.encode

                Nothing ->
                    ImpactSet.encode complement
    in
    EU.optionalPropertiesObject
        [ ( "cropDiversity", complementsResultsImpacts.cropDiversity |> Maybe.map encodeComplement )
        , ( "forest", complementsResultsImpacts.forest |> Maybe.map encodeComplement )
        , ( "hedges", complementsResultsImpacts.hedges |> Maybe.map encodeComplement )
        , ( "microfibers", complementsResultsImpacts.microfibers |> Maybe.map encodeComplement )
        , ( "outOfEuropeEOL", complementsResultsImpacts.outOfEuropeEOL |> Maybe.map encodeComplement )
        , ( "permanentPasture", complementsResultsImpacts.permanentPasture |> Maybe.map encodeComplement )
        , ( "plotSize", complementsResultsImpacts.plotSize |> Maybe.map encodeComplement )
        ]


encodeResults : Maybe Trigram -> Results -> Encode.Value
encodeResults maybeTrigram (Results results) =
    EU.optionalPropertiesObject
        [ ( "label", results.label |> Maybe.map Encode.string )
        , ( "stage", results.stage |> Maybe.map (stageToString >> Encode.string) )
        , ( "mass", results.mass |> Mass.inKilograms |> Encode.float |> Just )
        , ( "materialType", results.materialType |> Maybe.map (Category.materialTypeToString >> Encode.string) )
        , ( "quantity", results.quantity |> Encode.int |> Just )
        , ( "complementsImpacts"
          , results.complementsImpacts |> encodeComplementsResultsImpacts maybeTrigram |> Just
          )
        , ( "impacts"
          , Just <|
                case maybeTrigram of
                    Just trigram ->
                        results.impacts
                            |> ImpactSet.getImpact trigram
                            |> Impact.encode

                    Nothing ->
                        ImpactSet.encode results.impacts
          )
        , ( "items", results.items |> Encode.list (encodeResults maybeTrigram) |> Just )
        ]


encodeTransportOptions : TransportOptions -> Maybe Encode.Value
encodeTransportOptions { byAir, cooling } =
    let
        fields =
            List.filterMap identity
                [ if byAir == defaultTransportOptions.byAir then
                    Nothing

                  else
                    Just ( "byAir", Split.encodePercent byAir )
                , cooling |> Maybe.map (\c -> ( "cooling", Encode.bool c ))
                ]
    in
    if List.isEmpty fields then
        Nothing

    else
        Just (Encode.object fields)


{-| Common reusable error strings
-}
errors :
    { elementNotFound : String
    , itemNotFound : String
    }
errors =
    { elementNotFound = "Élément introuvable"
    , itemNotFound = "Item introuvable"
    }


{-| Map assembly operations to their Process.
-}
expandAssembly : List Process -> List Process.Id -> Result String (List Process)
expandAssembly processes operations =
    operations
        |> RE.combineMap (\id -> processes |> Process.findById id)


{-| Resolve full use consumption processes linked to their respective ids
-}
expandConsumptions : List Process -> List Consumption -> Result String (List ExpandedQuantifiedProcess)
expandConsumptions processes =
    List.map
        (\useConsumption ->
            { amount = Maybe.withDefault (Amount.fromFloat 0) useConsumption.amount
            , processId = useConsumption.processId
            }
        )
        >> expandQuantifiedProcesses processes


{-| Turn an Element to an ExpandedElement
-}
expandElement : DataContainer db -> Element -> Result String ExpandedElement
expandElement ({ countries, processes } as db) { amount, material, transforms } =
    Ok (ExpandedElement amount)
        |> RE.andMap
            (Ok (\country process -> { country = country, process = process })
                |> RE.andMap (Country.resolveMaybe material.country countries)
                |> RE.andMap (Process.findById material.id processes)
            )
        |> RE.andMap (expandTransforms db transforms)


{-| Take a list of elements and resolve them with fully qualified processes
-}
expandElements : DataContainer db -> List Element -> Result String (List ExpandedElement)
expandElements db =
    RE.combineMap (expandElement db)


expandItem : DataContainer db -> Item -> Result String ExpandedItem
expandItem db { custom, id, quantity } =
    case id of
        Just id_ ->
            db.components
                |> findById id_
                |> Result.andThen (expandExistingItem db custom quantity)

        Nothing ->
            expandNewItem db custom quantity


expandExistingItem : DataContainer db -> Maybe Custom -> Quantity -> Component -> Result String ExpandedItem
expandExistingItem db custom quantity component =
    custom
        |> customElements component
        |> expandElements db
        |> Result.map
            (\expandedElements ->
                { component = custom |> componentFromCustom (Just component)
                , elements = expandedElements
                , quantity = quantity
                }
            )


expandNewItem : DataContainer db -> Maybe Custom -> Quantity -> Result String ExpandedItem
expandNewItem db custom quantity =
    let
        newComponent =
            custom |> componentFromCustom Nothing
    in
    Ok ExpandedItem
        |> RE.andMap (Ok newComponent)
        |> RE.andMap
            (custom
                |> customElements newComponent
                |> expandElements db
            )
        |> RE.andMap (Ok quantity)


{-| Take a list of component items and resolve them with actual components and processes
-}
expandItems : DataContainer a -> List Item -> Result String (List ExpandedItem)
expandItems db =
    List.map (expandItem db) >> RE.combine


{-| Resolve packaging Amount and fully qualified Process
-}
expandPackagings : List Process -> List Packaging -> Result String (List ExpandedQuantifiedProcess)
expandPackagings processes =
    List.map (\(Packaging quantifiedProcess) -> quantifiedProcess)
        >> expandQuantifiedProcesses processes


{-| Expands a QuantifiedProcess, resolving its Process.Id to an actuel Process
-}
expandQuantifiedProcesses : List Process -> List QuantifiedProcess -> Result String (List ExpandedQuantifiedProcess)
expandQuantifiedProcesses processes =
    List.map
        (\{ amount, processId } ->
            processes
                |> Process.findById processId
                |> Result.map (ExpandedQuantifiedProcess amount)
        )
        >> RE.combine


{-| Turn a list of localized processes into expanded localized processes
-}
expandTransforms : DataContainer db -> List LocalizedProcess -> Result String (List ExpandedLocalizedProcess)
expandTransforms { countries, processes } =
    List.map
        (\{ country, id } ->
            Ok ExpandedLocalizedProcess
                |> RE.andMap (Country.resolveMaybe country countries)
                |> RE.andMap (Process.findById id processes)
        )
        >> RE.combine


extractAmount : Results -> Amount
extractAmount (Results { amount }) =
    amount


extractComplementsImpacts : Results -> ComplementsResultsImpacts
extractComplementsImpacts (Results { complementsImpacts }) =
    complementsImpacts


extractImpacts : Results -> Impacts
extractImpacts (Results { impacts }) =
    impacts


extractItems : Results -> List Results
extractItems (Results { items }) =
    items


extractMass : Results -> Mass
extractMass (Results { mass }) =
    mass


extractStage : Results -> Maybe Stage
extractStage (Results { stage }) =
    stage


{-| Extracts the unit mass of a Results item line

Note: in case of a quantity of 0, the unit mass is the total mass.

-}
extractUnitMass : Results -> Mass
extractUnitMass (Results { mass, quantity }) =
    if quantity == 0 then
        mass

    else
        mass |> Quantity.divideBy (toFloat quantity)


{-| Final element amount once the item unit mass is applied.

Take an element amount and apply the item unit mass ratio to it.

-}
finalElementAmount : DataContainer db -> Component -> Item -> Amount -> Result String Amount
finalElementAmount db component item amount =
    item.unitMass
        |> unitMassRatio db (item.custom |> customElements component)
        |> Result.map (\ratio -> amount |> Amount.applyRatio ratio)


{-| Lookup a Component from a provided Id
-}
findById : Id -> List Component -> Result String Component
findById id =
    LE.find (.id >> (==) (Just id))
        >> Result.fromMaybe ("Aucun composant avec id=" ++ idToString id)


{-| Get the assembly operations:

  - from the query itself when set (`Just`, including an explicit empty list)
  - or the ones from the product category if not set
  - or an empty list if product category is not set

-}
getAssemblyOperations : Requirements db -> Query -> List Process.Id
getAssemblyOperations { db } query =
    case query.assembly.operations of
        Just operations ->
            operations

        Nothing ->
            query
                |> getProductCategory db.products
                |> Maybe.map .assembly
                |> Maybe.withDefault []


getAvailableDistributionProcesses : DataContainer db -> Sector -> List Process
getAvailableDistributionProcesses db sector =
    db.processes
        |> Sector.anyOf [ sector ]
        |> Process.listByCategory Category.Distribution
        |> List.filter (.unit >> (==) Process.CubicMeter)


{-| Get the use-stage consumptions:

  - from the query itself when set (`Just`, including an explicit empty list)
  - or the ones from the product category if not set
  - or an empty list if product category is not set

-}
getConsumptions : Requirements db -> Query -> List Consumption
getConsumptions { db } query =
    case query.consumptions of
        Just consumptions ->
            consumptions

        Nothing ->
            query
                |> getProductCategory db.products
                |> Maybe.map .consumptions
                |> Maybe.withDefault []


{-| Get the deadstock rate of query product category if any, or 0% by default.
-}
getDeadstocks : Requirements db -> Query -> Split
getDeadstocks { db } query =
    query
        |> getProductCategory db.products
        |> Maybe.map .deadstocks
        |> Maybe.withDefault Split.zero


{-| Get the distribution process:

  - from the query itself when set
  - or the one from the product category if not set
  - or the default one for the sector if product category is not set

-}
getDistributionProcessId : Requirements db -> Query -> Maybe Process.Id
getDistributionProcessId { config, db, sector } query =
    case query.distribution of
        Just processId ->
            Just processId

        Nothing ->
            case query |> getProductCategory db.products |> Maybe.andThen .distribution of
                Just processId ->
                    Just processId

                Nothing ->
                    config.distribution.defaultProcess
                        |> Sector.dictGetMaybe sector
                        |> Maybe.map .id


{-| Retrieve a documentation link from config, if defined
Note: proxified from Config for convenience
-}
getDocLink : Config.Config -> Sector -> String -> Maybe String
getDocLink =
    Config.getDocLink


{-| Retrieves a distribution process for a query, using an explicit distribution id
when provided, falling back to the selected product category default, then to the
sectored default from config.
-}
getDistributionProcess : Requirements db -> Query -> Result DistributionProcessError Process
getDistributionProcess ({ db, sector } as requirements) query =
    case getDistributionProcessId requirements query of
        Just processId ->
            getAvailableDistributionProcesses db sector
                |> Process.findById processId
                |> Result.mapError DistributionGenericError

        Nothing ->
            Err DistributionNothingAvailable


{-| Compute the mass of an element, as implied by its amount and process
-}
getElementMass : DataContainer db -> Element -> Result String Mass
getElementMass db element =
    expandElement db element
        |> Result.map (\{ amount, material } -> massFromProcess amount material.process)


{-| Get an element's results at a given location in the results tree.
-}
getElementResult : ( Index, Index ) -> Results -> Result String Results
getElementResult ( itemIndex, elementIndex ) productionResults =
    extractItems productionResults
        |> LE.getAt itemIndex
        |> Result.fromMaybe errors.itemNotFound
        |> Result.andThen (extractItems >> LE.getAt elementIndex >> Result.fromMaybe errors.elementNotFound)


getEndOfLifeDetailedImpacts : Requirements db -> Bool -> LifeCycle -> DetailedEndOfLifeImpacts
getEndOfLifeDetailedImpacts { config, sector } recyclable lifeCycle =
    let
        productionMass =
            extractMass lifeCycle.production

        -- Note: Assembly losses and dead stock increase each element's incoming mass, so
        -- `productionMass` is the mass before those losses. End-of-life impacts are per material
        -- category, so scale every category by the same factor to bring those masses back to `productMass`
        massScaleRatio =
            if lifeCycle.productMass == Quantity.zero then
                1

            else
                Mass.inKilograms lifeCycle.productMass / Mass.inKilograms productionMass

        collectionRatio =
            sector |> getEndOfLifeSectorCollectionRate config recyclable

        nonCollectionRatio =
            Split.complement collectionRatio

        applyStrategies : Mass -> EndOfLifeStrategies -> ( Mass, EndOfLifeStrategies )
        applyStrategies mass { incinerating, landfilling, recycling } =
            ( mass
            , { incinerating = { incinerating | impacts = incinerating |> computeShareImpacts mass }
              , landfilling = { landfilling | impacts = landfilling |> computeShareImpacts mass }
              , recycling = { recycling | impacts = recycling |> computeShareImpacts mass }
              }
            )
    in
    lifeCycle.production
        |> getMaterialDistribution
        |> AnyDict.map
            (\materialCategory mass ->
                let
                    -- Bring this category's pre-assembly mass back to the finished product
                    scaledMass =
                        mass |> Quantity.multiplyBy massScaleRatio
                in
                { collected =
                    config.endOfLife.strategies.collected
                        |> AnyDict.get materialCategory
                        |> Maybe.withDefault config.endOfLife.strategies.default
                        |> applyStrategies (collectionRatio |> Split.applyToQuantity scaledMass)
                , nonCollected =
                    config.endOfLife.strategies.nonCollected
                        |> AnyDict.get materialCategory
                        |> Maybe.withDefault config.endOfLife.strategies.default
                        |> applyStrategies (nonCollectionRatio |> Split.applyToQuantity scaledMass)
                }
            )
        |> AnyDict.toList
        |> AnyDict.fromList Category.materialTypeToString


getEndOfLifeImpacts : Requirements db -> Bool -> LifeCycle -> Impacts
getEndOfLifeImpacts ({ config, sector } as requirements) recyclable lifeCycle =
    if config.endOfLife |> Config.sectorEnabled sector then
        lifeCycle
            |> getEndOfLifeDetailedImpacts requirements recyclable
            |> AnyDict.map
                (\_ { collected, nonCollected } ->
                    let
                        ( collectedStrategies, nonCollectedStrategies ) =
                            ( Tuple.second collected, Tuple.second nonCollected )
                    in
                    [ collectedStrategies.incinerating
                    , collectedStrategies.landfilling
                    , collectedStrategies.recycling
                    , nonCollectedStrategies.incinerating
                    , nonCollectedStrategies.landfilling
                    , nonCollectedStrategies.recycling
                    ]
                        |> List.map .impacts
                        |> ImpactSet.sumImpacts
                )
            |> AnyDict.values
            |> ImpactSet.sumImpacts

    else
        ImpactSet.empty


getEndOfLifeSectorCollectionRate : Config -> Bool -> Sector -> Split
getEndOfLifeSectorCollectionRate { endOfLife } recyclable sector =
    if recyclable then
        endOfLife.sectorCollectionRates
            |> AnyDict.get sector
            -- Assume every material is fully collected by default
            |> Maybe.withDefault Split.full

    else
        Split.zero


getEndOfLifeTotalMass : Requirements db -> LifeCycle -> Float
getEndOfLifeTotalMass requirements =
    getEndOfLifeDetailedImpacts requirements True
        >> AnyDict.values
        >> List.concatMap
            (\{ collected, nonCollected } ->
                [ Mass.inKilograms <| Tuple.first collected
                , Mass.inKilograms <| Tuple.first nonCollected
                ]
            )
        >> List.sum


{-| Get an element's country last transform if any, or the country of its material otherwise.
-}
getFinalElementCountry : ExpandedElement -> Maybe Country
getFinalElementCountry { material, transforms } =
    LE.last transforms
        |> Maybe.map .country
        |> Maybe.withDefault material.country


getPackagingProcessId : Packaging -> Process.Id
getPackagingProcessId (Packaging { processId }) =
    processId


{-| Compute mass distribution by material types
-}
getMaterialDistribution : Results -> MaterialDict Mass
getMaterialDistribution (Results results) =
    results.items
        -- component level
        -- propagate component quantity to children elements
        |> List.concatMap
            (\(Results { quantity, items }) -> items |> List.map (\item -> ( quantity, item )))
        -- element level
        -- propagate element unit mass to material children
        |> List.concatMap
            (\( quantity, Results { items, mass } ) -> items |> List.map (\item -> ( quantity, mass, item )))
        -- exclude whatever doesn't have a material type and isn't tagged as material
        |> List.filter
            (\( _, _, Results { materialType, stage } ) -> materialType /= Nothing && stage == Just MaterialStage)
        -- sum masses per material types
        |> List.foldl
            (\( quantity, unitMass, Results { materialType } ) acc ->
                let
                    materialCategory =
                        materialType |> Maybe.withDefault Category.OtherMaterial

                    totalMass =
                        unitMass |> Quantity.multiplyBy (toFloat quantity)
                in
                acc
                    |> AnyDict.update materialCategory
                        (Maybe.map (Quantity.plus totalMass)
                            >> Maybe.withDefault totalMass
                            >> Just
                        )
            )
            (AnyDict.empty Category.materialTypeToString)


getProductCategory : List ProductCategory -> Query -> Maybe ProductCategory
getProductCategory products { product } =
    product
        |> resolveProductCategory products
        |> Result.toMaybe
        |> Maybe.withDefault Nothing


{-| The sequence of assembly and deastock quantity variations for a given simulation.

Note: "Unsold" goods are already assembled, so deadstock is inflated before the
assembly losses.

-}
getQueryQtyVariations : Requirements db -> Query -> Result String (List QuantityVariationRatio)
getQueryQtyVariations ({ db } as requirements) query =
    query
        |> getAssemblyOperations requirements
        |> expandAssembly db.processes
        |> Result.map
            (\operations ->
                (operations |> List.map .qtyVariationRatio)
                    -- deadstock is the last quantity variation: unsold goods are already assembled
                    ++ [ deadstockQtyVariation requirements query ]
            )


{-| Create a list of expanded elements with their associated results and parent item quantity.
-}
getResultedElementList : Results -> List ExpandedItem -> Result String (List ResultedElement)
getResultedElementList productionResults =
    List.indexedMap
        (\itemIndex expandedItem ->
            expandedItem.elements
                |> List.indexedMap
                    (\elementIndex expandedElement ->
                        productionResults
                            |> getElementResult ( itemIndex, elementIndex )
                            |> Result.map (\results -> ( expandedItem.quantity, expandedElement, results ))
                    )
        )
        >> List.concat
        >> RE.combine


getTotalImpacts : Results -> Impacts
getTotalImpacts (Results { impacts, complementsImpacts }) =
    ImpactSet.sumImpacts
        [ impacts
        , complementsImpacts |> Complement.mergeComplementsResultsImpacts
        ]


getTotalTransportImpacts : LifeCycleTransport -> Impacts
getTotalTransportImpacts transports =
    ImpactSet.sumImpacts
        [ transports.toAssembly.impacts
        , transports.toDistribution.impacts
        ]


{-| Find the country a new transform should default to either:

  - the one of the step it will follow, that is the last existing transform of the target element
  - or its material when no transforms are present yet

-}
getTransformDefaultCountry : TargetItem -> Maybe Index -> List Item -> Maybe CountryCode.Code
getTransformDefaultCountry targetItem maybeElementIndex items =
    maybeElementIndex
        |> Maybe.andThen
            (\elementIndex ->
                items
                    |> itemElements targetItem
                    |> LE.getAt elementIndex
            )
        |> Maybe.andThen
            (\{ material, transforms } ->
                case LE.last transforms of
                    Just lastTransform ->
                        lastTransform.country

                    Nothing ->
                        material.country
            )


{-| Get the to-distribution cooling option:

  - from the query itself when set
  - or the one from the product category if not set
  - or `False` if product category is not set

-}
getTransportCooling : Requirements db -> Query -> Bool
getTransportCooling { db } query =
    case query.transportOptions.cooling of
        Just cooling ->
            cooling

        Nothing ->
            query
                |> getProductCategory db.products
                |> Maybe.map .cooling
                |> Maybe.withDefault False


idFromString : String -> Result String Id
idFromString =
    Uuid.fromString >> Result.map Id


idToString : Id -> String
idToString (Id uuid) =
    Uuid.toString uuid


isCustomized : Component -> Custom -> Bool
isCustomized component custom =
    case component.id of
        Just _ ->
            List.any identity
                [ custom.elements /= component.elements
                , custom.name /= Nothing && custom.name /= Just component.name
                ]

        -- New component are always customized
        Nothing ->
            True


isEmpty : Component -> Bool
isEmpty component =
    List.isEmpty component.elements


itemElements : TargetItem -> List Item -> List Element
itemElements ( component, itemIndex ) =
    LE.getAt itemIndex
        >> Maybe.andThen .custom
        >> customElements component


itemToComponent : DataContainer db -> Item -> Result String Component
itemToComponent { components } { custom, id } =
    case id of
        Just id_ ->
            findById id_ components
                |> Result.map (\component -> custom |> componentFromCustom (Just component))

        Nothing ->
            custom |> componentFromCustom Nothing |> Ok


itemToString : DataContainer db -> Item -> Result String String
itemToString db { custom, id, quantity } =
    let
        toString component =
            custom
                |> customElements component
                |> RE.combineMap (elementToString db.processes)
                |> Result.map (String.join " | ")
                |> Result.map
                    (\processesString ->
                        String.fromInt (quantityToInt quantity)
                            ++ " "
                            ++ (custom |> componentFromCustom (Just component) |> .name)
                            ++ " [ "
                            ++ processesString
                            ++ " ]"
                    )
    in
    case id of
        Just id_ ->
            findById id_ db.components
                |> Result.andThen toString

        Nothing ->
            custom
                |> componentFromCustom Nothing
                |> toString


itemsToString : DataContainer db -> List Item -> Result String String
itemsToString db =
    RE.combineMap (itemToString db)
        >> Result.map (String.join ", ")


loadEnergyMixes : Config -> Maybe Country -> Result String EnergyMixes
loadEnergyMixes config =
    Maybe.map
        (\{ electricityProcess, heatProcess } -> Ok <| EnergyMixes electricityProcess heatProcess)
        >> Maybe.withDefault
            (Ok
                { elec = config.production.defaultElecProcess
                , heat = config.production.defaultHeatProcess
                }
            )


mapItems : (List Item -> List Item) -> Query -> Query
mapItems fn query =
    setQueryItems (fn query.items) query


{-| Converts a process amount to a mass in kilograms.

  - Kilogram processes: the amount is already a mass
  - Other units: amount × massPerUnit (density). Missing density yields 0 kg.

-}
massFromProcess : Amount -> Process -> Mass
massFromProcess amount process =
    Mass.kilograms <|
        if process.unit == Process.Kilogram then
            Amount.toFloat amount

        else
            Amount.toFloat amount * Maybe.withDefault 0 process.massPerUnit


nonLocalizedExpandedProcess : Process -> ExpandedLocalizedProcess
nonLocalizedExpandedProcess process =
    { country = Nothing, process = process }


nonLocalizedProcess : Process.Id -> LocalizedProcess
nonLocalizedProcess id =
    { country = Nothing, id = id }


packaging : Amount -> Process.Id -> Packaging
packaging amount =
    QuantifiedProcess amount >> Packaging


parseBase64Query : Parser (Maybe Query -> a) a
parseBase64Query =
    Parser.custom "QUERY" <|
        decodeBase64Query
            >> Result.toMaybe
            >> Just


{-| Proxified for convenience
-}
parseConfig : DataContainer db -> String -> Result String Config
parseConfig =
    Config.parse


productionItemToLabel : ProductionItem -> String
productionItemToLabel productionItem =
    case productionItem of
        ComponentItem { name } ->
            name

        MaterialItem process ->
            Process.getDisplayName process


quantifiedProcessesToString : String -> List ExpandedQuantifiedProcess -> String
quantifiedProcessesToString label processes =
    processes
        |> List.map (\{ amount, process } -> amountProcessToString amount process)
        |> String.join ", "
        |> (++) (label ++ "\u{00A0}: ")


quantityFromInt : Int -> Quantity
quantityFromInt int =
    Quantity int


quantityToInt : Quantity -> Int
quantityToInt (Quantity int) =
    int


queryAssemblyToString : DataContainer db -> Assembly -> Result String (Maybe String)
queryAssemblyToString db { country, operations } =
    Result.map2
        (\maybeCountry maybeOperations ->
            case ( maybeCountry, maybeOperations ) of
                ( Nothing, Nothing ) ->
                    Nothing

                ( Just name, Nothing ) ->
                    Just ("Assemblage (" ++ name ++ ")")

                ( Nothing, Just ops ) ->
                    Just ("Assemblage\u{00A0}: " ++ ops)

                ( Just name, Just ops ) ->
                    Just ("Assemblage (" ++ name ++ ")\u{00A0}: " ++ ops)
        )
        (case country of
            Just code ->
                Country.findByCode code db.countries
                    |> Result.map (.name >> Just)

            Nothing ->
                Ok Nothing
        )
        (case operations of
            Just [] ->
                Ok (Just "aucun")

            Just ids ->
                ids
                    |> RE.combineMap (\id -> Process.findById id db.processes |> Result.map Process.getDisplayName)
                    |> Result.map (String.join ", " >> Just)

            Nothing ->
                Ok Nothing
        )


queryConsumptionsToString : DataContainer db -> Maybe (List Consumption) -> Result String (Maybe String)
queryConsumptionsToString db maybeConsumptions =
    case maybeConsumptions of
        Just [] ->
            Ok Nothing

        Just consumptions ->
            expandConsumptions db.processes consumptions
                |> Result.map (quantifiedProcessesToString "Consommation" >> Just)

        Nothing ->
            Ok Nothing


queryDistributionToString : DataContainer db -> Maybe Process.Id -> Result String (Maybe String)
queryDistributionToString db maybeProcessId =
    case maybeProcessId of
        Just processId ->
            Process.findById processId db.processes
                |> Result.map (\process -> Just ("Distribution\u{00A0}: " ++ Process.getDisplayName process))

        Nothing ->
            Ok Nothing


queryItemsToString : DataContainer db -> List Item -> Result String (Maybe String)
queryItemsToString db items =
    if List.isEmpty items then
        Ok Nothing

    else
        itemsToString db items
            |> Result.map Just


queryPackagingsToString : DataContainer db -> List Packaging -> Result String (Maybe String)
queryPackagingsToString db packagings =
    if List.isEmpty packagings then
        Ok Nothing

    else
        expandPackagings db.processes packagings
            |> Result.map (quantifiedProcessesToString "Emballage" >> Just)


queryProductToString : DataContainer db -> Maybe ProductCategory.Id -> Result String (Maybe String)
queryProductToString { products } maybeProductId =
    maybeProductId
        |> resolveProductCategory products
        |> Result.map (Maybe.map .label)


queryToString : DataContainer db -> Query -> Result String String
queryToString db query =
    [ queryProductToString db query.product
    , queryItemsToString db query.items
    , queryAssemblyToString db query.assembly
    , queryPackagingsToString db query.packagings
    , queryDistributionToString db query.distribution
    , queryConsumptionsToString db query.consumptions
    ]
        |> RE.combine
        |> Result.map (List.filterMap identity >> String.join ", ")


removeAssemblyOperation : Requirements db -> Index -> Query -> Query
removeAssemblyOperation requirements index ({ assembly } as query) =
    { query
        | assembly =
            { assembly
                | operations = Just (getAssemblyOperations requirements query |> LE.removeAt index)
            }
    }


removeConsumption : Requirements db -> Index -> Query -> Query
removeConsumption requirements index query =
    { query | consumptions = Just (getConsumptions requirements query |> LE.removeAt index) }


{-| Remove an element from an item
-}
removeElement : TargetElement -> List Item -> List Item
removeElement ( targetItem, elementIndex ) =
    updateItemCustom targetItem
        (\custom ->
            { custom
                | elements =
                    custom.elements |> LE.removeAt elementIndex
            }
        )


removeElementTransform : TargetElement -> Index -> List Item -> List Item
removeElementTransform targetElement transformIndex =
    updateElement targetElement <|
        \el -> { el | transforms = el.transforms |> LE.removeAt transformIndex }


removePackaging : Index -> Query -> Query
removePackaging index query =
    { query | packagings = query.packagings |> LE.removeAt index }


{-| Resolve and expand an optional product category id against the database:

  - `Ok Nothing` when no id is set
  - `Err` when the id is unknown

-}
resolveProductCategory : List ProductCategory -> Maybe ProductCategory.Id -> Result String (Maybe ProductCategory)
resolveProductCategory products maybeProductId =
    case maybeProductId of
        Just productId ->
            products
                |> ProductCategory.findById productId
                |> Result.map Just

        Nothing ->
            Ok Nothing


{-| Scale the amounts of a list of elements against a ratio
-}
scaleElementAmounts : Unit.Ratio -> List Element -> List Element
scaleElementAmounts ratio =
    List.map
        (\element ->
            { element
                | amount = element.amount |> Amount.applyRatio ratio
            }
        )


{-| Scale the amounts of a list of elements against a unit mass
-}
scaleElementsToUnitMass : DataContainer db -> Maybe Mass -> List Element -> Result String (List Element)
scaleElementsToUnitMass db maybeUnitMass elements =
    case maybeUnitMass of
        Just _ ->
            maybeUnitMass
                |> unitMassRatio db elements
                |> Result.map (\ratio -> elements |> scaleElementAmounts ratio)

        Nothing ->
            Ok elements


setElementMaterial : DataContainer db -> TargetElement -> Process -> List Item -> Result String (List Item)
setElementMaterial db targetElement material items =
    if not <| List.member Category.Material material.categories then
        Err "Seuls les procédés de catégorie `material` sont mobilisables comme matière"

    else
        items
            |> updateElement targetElement
                (\el ->
                    let
                        materialType =
                            List.head (Process.getMaterialTypes material)
                    in
                    { el
                      -- preserve initial material country
                        | material = { country = el.material.country, id = material.id }

                        -- preserve compatible transforms
                        , transforms =
                            el.transforms
                                |> List.map
                                    (\localizedProcess ->
                                        db.processes
                                            |> Process.findById localizedProcess.id
                                            |> Result.map (\fullProcess -> ( localizedProcess, fullProcess ))
                                    )
                                |> RE.combine
                                |> Result.map
                                    (List.filter
                                        (\( _, transform ) ->
                                            materialType /= Nothing && List.head (Process.getMaterialTypes transform) == materialType
                                        )
                                    )
                                |> Result.map (List.map Tuple.first)
                                |> Result.withDefault []
                    }
                )
            |> Ok


setQueryItems : List Item -> Query -> Query
setQueryItems items query =
    let
        currentAssembly =
            query.assembly
    in
    { query
        | assembly =
            { currentAssembly
                | country =
                    if List.isEmpty items then
                        Nothing

                    else
                        currentAssembly.country
            }
        , items = items
    }


setTransportByAir : Split -> Query -> Query
setTransportByAir byAir ({ transportOptions } as query) =
    { query | transportOptions = { transportOptions | byAir = byAir } }


setTransportCooling : Bool -> Query -> Query
setTransportCooling cooling ({ transportOptions } as query) =
    { query | transportOptions = { transportOptions | cooling = Just cooling } }


stagesImpacts : LifeCycle -> Stages (Maybe Impacts)
stagesImpacts lifeCycle =
    lifeCycle.production
        |> extractItems
        -- component level
        |> List.concatMap extractItems
        -- element level
        |> List.concatMap extractItems
        |> List.foldl
            (\(Results { impacts, stage }) acc ->
                case stage of
                    Just AssemblyStage ->
                        { acc | assembly = acc.assembly |> Maybe.map (\i -> ImpactSet.sumImpacts [ i, impacts ]) }

                    Just MaterialStage ->
                        { acc | materials = acc.materials |> Maybe.map (\i -> ImpactSet.sumImpacts [ i, impacts ]) }

                    Just TransformStage ->
                        { acc | transform = acc.transform |> Maybe.map (\i -> ImpactSet.sumImpacts [ i, impacts ]) }

                    Just TransportStage ->
                        { acc | transports = acc.transports |> Maybe.map (\i -> ImpactSet.sumImpacts [ i, impacts ]) }

                    Nothing ->
                        acc
            )
            { assembly =
                lifeCycle.assembly
                    |> extractImpacts
                    |> (\impacts ->
                            if impacts == ImpactSet.empty then
                                Nothing

                            else
                                Just impacts
                       )
            , distribution = lifeCycle.distribution.impacts |> Just
            , endOfLife = lifeCycle.endOfLife |> Just
            , materials = Just ImpactSet.empty
            , packaging = lifeCycle.packaging |> ImpactSet.sumImpacts |> Just
            , transform = Just ImpactSet.empty
            , transports = getTotalTransportImpacts lifeCycle.transports |> Just
            , trims = Nothing
            , usage = lifeCycle.use |> ImpactSet.sumImpacts |> Just
            }


stageToString : Stage -> String
stageToString stage =
    case stage of
        AssemblyStage ->
            "assembly"

        MaterialStage ->
            "material"

        TransformStage ->
            "transformation"

        TransportStage ->
            "transport"


sumLifeCycleImpacts : LifeCycle -> Impacts
sumLifeCycleImpacts lifeCycle =
    ImpactSet.sumImpacts
        [ extractImpacts lifeCycle.production
        , extractComplementsImpacts lifeCycle.production |> Complement.mergeComplementsResultsImpacts
        , extractImpacts lifeCycle.assembly
        , lifeCycle.distribution.impacts
        , lifeCycle.endOfLife
        , lifeCycle.packaging |> ImpactSet.sumImpacts
        , lifeCycle.transports.toAssembly.impacts
        , lifeCycle.transports.toDistribution.impacts
        , lifeCycle.use |> ImpactSet.sumImpacts
        ]


{-| Compute the ratio between a mass (usually a unit mass) and the total mass of a
list of elements (a component elements)
-}
unitMassRatio : DataContainer db -> List Element -> Maybe Mass -> Result String Unit.Ratio
unitMassRatio db elements maybeUnitMass =
    case maybeUnitMass of
        Just unitMass ->
            elements
                |> List.map (getElementMass db)
                |> RE.combine
                |> Result.map (List.foldl Quantity.plus Quantity.zero)
                |> Result.andThen
                    (\unscaledMass ->
                        if unscaledMass == Quantity.zero then
                            Err <|
                                "Impossible de spécifier la masse unitaire d’un composant lorsque "
                                    ++ "la masse des éléments qui le constituent est nulle"

                        else
                            Ok <| Unit.ratio (Mass.inKilograms unitMass / Mass.inKilograms unscaledMass)
                    )

        Nothing ->
            Ok (Unit.ratio 1)


targetElementToString : TargetElement -> String
targetElementToString ( ( _, index ), elementIndex ) =
    String.join "-" [ String.fromInt index, String.fromInt elementIndex ]


toSearchableString : DataContainer db -> Component -> String
toSearchableString db component =
    String.join " "
        [ component.id |> Maybe.map idToString |> Maybe.withDefault ""
        , component.name
        , component.comment |> Maybe.withDefault ""
        , component |> elementsToString db |> Result.withDefault ""
        ]


transformListToString : List ExpandedLocalizedProcess -> String
transformListToString =
    List.map
        (\{ country, process } ->
            Process.getDisplayName process
                ++ (case country of
                        Just { name } ->
                            " (" ++ name ++ ")"

                        Nothing ->
                            ""
                   )
        )
        >> String.join ", "


{-| Update a list of component items that may fail
-}
tryMapItems : (List Item -> Result String (List Item)) -> Query -> Result String Query
tryMapItems fn query =
    fn query.items
        |> Result.map (\items -> setQueryItems items query)


updateAssemblyCountry : Maybe CountryCode.Code -> Query -> Query
updateAssemblyCountry country ({ assembly } as query) =
    { query | assembly = { assembly | country = country } }


updateConsumptionAmount : Requirements db -> Index -> Amount -> Query -> Query
updateConsumptionAmount requirements index amount query =
    { query
        | consumptions =
            Just
                (getConsumptions requirements query
                    |> LE.updateAt index
                        (\useConsumption ->
                            case useConsumption.amount of
                                Just _ ->
                                    { useConsumption | amount = Just amount }

                                Nothing ->
                                    useConsumption
                        )
                )
    }


updateCustom : Component -> (Custom -> Custom) -> Maybe Custom -> Maybe Custom
updateCustom component fn maybeCustom =
    case maybeCustom of
        Just custom ->
            let
                updated =
                    fn custom
            in
            if isCustomized component updated then
                Just updated

            else
                Nothing

        Nothing ->
            Just <| fn { elements = component.elements, name = Nothing }


updateDistribution : Maybe Process.Id -> Query -> Query
updateDistribution maybeProcessId query =
    { query | distribution = maybeProcessId }


{-| Update the product in the query, resetting product-dependent fields along the way
-}
updateProduct : Maybe ProductCategory -> Query -> Query
updateProduct maybeProduct ({ assembly, transportOptions } as query) =
    let
        reset maybeProductId =
            { query
                | assembly = { assembly | operations = Nothing }
                , consumptions = Nothing
                , distribution = Nothing
                , product = maybeProductId
                , transportOptions = { transportOptions | cooling = Nothing }
            }
    in
    case maybeProduct of
        Just product ->
            if query.product == Just product.id then
                query

            else
                reset (Just product.id)

        Nothing ->
            reset Nothing


updateDurability : Unit.Ratio -> Query -> Query
updateDurability durability query =
    { query
        | durability =
            if durability == defaultDurability then
                Nothing

            else
                Just durability
    }


updateElement : TargetElement -> (Element -> Element) -> List Item -> List Item
updateElement ( ( component, itemIndex ), elementIndex ) update =
    updateItem itemIndex <|
        \item ->
            { item
                | custom =
                    item.custom
                        |> updateCustom component
                            (\custom ->
                                { custom
                                    | elements =
                                        custom.elements
                                            |> LE.updateAt elementIndex update
                                }
                            )
            }


{-| Update the amount of a target element in an Item. If the component's unit mass is known, apply
the ratio to all elements except the one being edited, so that those elements keep the final mass
they had under that unit mass once it is cleared.
-}
updateElementAmount : DataContainer db -> TargetElement -> Amount -> List Item -> Result String (List Item)
updateElementAmount db ( ( component, itemIndex ), elementIndex ) newAmount items =
    case LE.getAt itemIndex items of
        Just item ->
            let
                elements =
                    item.custom |> customElements component
            in
            if elementIndex < 0 || elementIndex >= List.length elements then
                Ok items

            else
                item.unitMass
                    |> unitMassRatio db elements
                    |> Result.map
                        (\ratio ->
                            let
                                -- apply the ratio to all elements except the one being edited
                                updatedElements =
                                    elements
                                        |> List.indexedMap
                                            (\index element ->
                                                if index == elementIndex then
                                                    { element | amount = newAmount }

                                                else
                                                    { element
                                                        | amount = element.amount |> Amount.applyRatio ratio
                                                    }
                                            )
                            in
                            items
                                |> updateItem itemIndex
                                    (\current ->
                                        { current
                                            | custom =
                                                -- write updated custom elements back to the item
                                                current.custom
                                                    |> updateCustom component
                                                        (\custom -> { custom | elements = updatedElements })

                                            -- clear unit mass value as it's no longer valid
                                            , unitMass = Nothing
                                        }
                                    )
                        )

        Nothing ->
            Ok items


updateElementMaterialCountry : TargetElement -> Maybe CountryCode.Code -> List Item -> List Item
updateElementMaterialCountry targetElement maybeCountryCode =
    updateElement targetElement <|
        \({ material } as el) -> { el | material = { material | country = maybeCountryCode } }


updateElementTransformCountry : TargetElement -> Index -> Maybe CountryCode.Code -> List Item -> List Item
updateElementTransformCountry targetElement transformIndex maybeCountryCode =
    updateElement targetElement <|
        \el ->
            { el
                | transforms =
                    el.transforms
                        |> LE.updateAt transformIndex (\step -> { step | country = maybeCountryCode })
            }


updateItemCustom : TargetItem -> (Custom -> Custom) -> List Item -> List Item
updateItemCustom ( component, itemIndex ) fn =
    updateItem itemIndex <|
        \item ->
            { item
                | custom =
                    item.custom
                        |> updateCustom component fn
            }


updateItemCustomName : TargetItem -> String -> List Item -> List Item
updateItemCustomName targetItem name =
    updateItemCustom targetItem <|
        \custom -> { custom | name = Just name }


updateItem : Index -> (Item -> Item) -> List Item -> List Item
updateItem itemIndex =
    LE.updateAt itemIndex


updatePackagingAmount : Index -> Amount -> Query -> Query
updatePackagingAmount index amount query =
    { query
        | packagings =
            query.packagings
                |> LE.updateAt index (\(Packaging p) -> Packaging { p | amount = amount })
    }


updateRecyclable : Bool -> Query -> Query
updateRecyclable recyclable query =
    { query | recyclable = recyclable }


{-| Return an Amount depending on the process category. If the process is mass dependent,
ignore provided amount and return the product mass in kilograms. Otherwise, return the amount.
-}
useProcessAmount : LifeCycle -> Process -> Amount -> Amount
useProcessAmount lifeCycle process amount =
    if List.member Category.ProductMassDependent process.categories then
        Amount.fromFloat <| Mass.inKilograms lifeCycle.productMass

    else
        amount


validateAssembly : Requirements db -> Query -> Result String Assembly
validateAssembly requirements query =
    Ok Assembly
        |> RE.andMap (validateCountry requirements query.assembly.country)
        |> RE.andMap
            (getAssemblyOperations requirements query
                |> RE.combineMap (validateAssemblyProcessId requirements)
                |> Result.map (always query.assembly.operations)
            )


validateAssemblyProcessesUnit : List Process -> Result String ()
validateAssemblyProcessesUnit processes =
    if not <| List.all (.unit >> (==) Process.Kilogram) processes then
        "Les procédés d’assemblage doivent être exprimés en kg\u{00A0}: "
            ++ (processes
                    |> List.filter (.unit >> (/=) Process.Kilogram)
                    |> List.map (\process -> Process.getDisplayName process ++ " (" ++ Process.unitToString process.unit ++ ")")
                    |> String.join ", "
               )
            |> Err

    else
        Ok ()


validateAssemblyProcessId : Requirements db -> Process.Id -> Result String Process.Id
validateAssemblyProcessId { db, sector } processId =
    case
        db.processes
            |> Sector.anyOf [ sector ]
            |> Process.findById processId
    of
        Err _ ->
            Err <|
                "Aucun procédé d’assemblage scopé "
                    ++ Sector.toLabel sector
                    ++ " avec cet id\u{202F}: "
                    ++ Process.idToString processId

        Ok process ->
            if not <| List.member Category.Assembly process.categories then
                Err "Le procédé n’est pas un assemblage"

            else if process.unit /= Process.Kilogram then
                Err "Le procédé d’assemblage doit accepter une masse en kg"

            else
                Ok process.id


validateConsumption : Requirements db -> Consumption -> Result String Consumption
validateConsumption requirements useConsumption =
    validateProcessId requirements useConsumption.processId
        |> Result.andThen (\_ -> Consumption.validate requirements.db.processes useConsumption)


validateCountry : Requirements db -> Maybe CountryCode.Code -> Result String (Maybe CountryCode.Code)
validateCountry { db, sector } maybeCountryCode =
    case maybeCountryCode of
        Just countryCode ->
            countryCode
                |> Country.validateForSector sector db.countries
                |> Result.map Just

        Nothing ->
            Ok Nothing


validateDistribution : Requirements db -> Maybe Process.Id -> Result String (Maybe Process.Id)
validateDistribution { db, sector } maybeProcessId =
    case maybeProcessId of
        Just processId ->
            case Process.findById processId db.processes of
                Err err ->
                    Err err

                Ok process ->
                    if not <| List.member Category.Distribution process.categories then
                        Err "Le procédé n'est pas une distribution"

                    else if process.unit /= Process.CubicMeter then
                        Err "Le procédé de distribution doit accepter un volume"

                    else if not <| List.member sector process.sectors then
                        Err <| "Le procédé " ++ Process.idToString processId ++ " n'est pas disponible pour le périmètre " ++ Sector.toLabel sector

                    else
                        Ok (Just processId)

        Nothing ->
            Ok Nothing


validateDurability : Requirements db -> Maybe Unit.Ratio -> Result String (Maybe Unit.Ratio)
validateDurability { config, sector } maybeDurability =
    case maybeDurability of
        Just durability ->
            if config.durability |> Config.sectorEnabled sector then
                durability
                    |> Config.validateDurability (Config.durabilityBounds sector config.durability)
                    |> Result.map Just

            else
                Err <| "La durabilité n'est pas activée pour le périmètre " ++ Sector.toLabel sector

        Nothing ->
            Ok Nothing


validateItem : List Component -> Item -> Result String Item
validateItem components item =
    if quantityToInt item.quantity < 1 then
        Err "La quantité doit être un nombre entier positif"

    else
        case item.id of
            Just id ->
                case findById id components of
                    Err err ->
                        Err err

                    Ok _ ->
                        -- component exists
                        Ok item

            Nothing ->
                -- component is being created
                Ok item


validatePackaging : Requirements db -> Packaging -> Result String Packaging
validatePackaging requirements (Packaging quantifiedProcess) =
    quantifiedProcess
        |> validateQuantifiedProcess requirements
        |> Result.map Packaging


validateProcessId : Requirements db -> Process.Id -> Result String Process.Id
validateProcessId { db, sector } processId =
    db.processes
        |> Sector.anyOf [ sector ]
        |> Process.findById processId
        |> Result.map .id
        |> Result.mapError
            (always <|
                "Aucun procédé scopé "
                    ++ Sector.toLabel sector
                    ++ " avec cet id: "
                    ++ Process.idToString processId
            )


validateQuantifiedProcess : Requirements db -> QuantifiedProcess -> Result String QuantifiedProcess
validateQuantifiedProcess requirements quantifiedProcess =
    Ok QuantifiedProcess
        |> RE.andMap (Amount.validate quantifiedProcess.amount)
        |> RE.andMap (validateProcessId requirements quantifiedProcess.processId)


validateQuery : Requirements db -> Query -> Result String Query
validateQuery ({ db } as requirements) query =
    Ok Query
        |> RE.andMap (validateAssembly requirements query)
        |> RE.andMap
            (getConsumptions requirements query
                |> RE.combineMap (validateConsumption requirements)
                |> Result.map (always query.consumptions)
            )
        |> RE.andMap (validateDistribution requirements (getDistributionProcessId requirements query))
        |> RE.andMap (validateDurability requirements query.durability)
        |> RE.andMap (query.items |> RE.combineMap (validateItem db.components))
        |> RE.andMap (query.packagings |> RE.combineMap (validatePackaging requirements))
        |> RE.andMap (validateProduct requirements query.product)
        |> RE.andMap (Ok query.recyclable)
        |> RE.andMap (Ok query.transportOptions)
        |> Result.mapError (\s -> "Requête invalide\u{202F}: " ++ s)


validateProduct : Requirements db -> Maybe ProductCategory.Id -> Result String (Maybe ProductCategory.Id)
validateProduct requirements maybeProductId =
    maybeProductId
        |> resolveProductCategory requirements.db.products
        |> Result.andThen
            (\maybeProduct ->
                case maybeProduct of
                    Just product ->
                        if requirements.sector == Sector.Generic product.sector then
                            Ok (Just product.id)

                        else
                            Err <|
                                "La catégorie de produit "
                                    ++ product.label
                                    ++ " n’est pas disponible pour le périmètre "
                                    ++ Sector.toLabel requirements.sector

                    Nothing ->
                        Ok Nothing
            )


validateTransformProcessesUnit : Process.Unit -> List ExpandedLocalizedProcess -> Result String (List ExpandedLocalizedProcess)
validateTransformProcessesUnit unit transforms =
    if not <| List.all (.process >> .unit >> (==) unit) transforms then
        "Les procédés de transformation ne partagent pas la même unité que la matière source ("
            ++ Process.unitToString unit
            ++ ")\u{00A0}: "
            ++ (transforms
                    |> List.filter (.process >> .unit >> (/=) unit)
                    |> List.map (\{ process } -> Process.getDisplayName process ++ " (" ++ Process.unitToString process.unit ++ ")")
                    |> String.join ", "
               )
            |> Err

    else
        Ok transforms
