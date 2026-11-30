module Data.Process.Category exposing
    ( Category(..)
    , Material(..)
    , MaterialDict
    , decodeList
    , decodeMaterialDict
    , encode
    , materialTypeToLabel
    , materialTypeToString
    , parseMaterialType
    , toLabel
    )

import Dict.Any as AnyDict exposing (AnyDict)
import Json.Decode as Decode exposing (Decoder)
import Json.Decode.Extra as DE
import Json.Encode as Encode
import Url.Parser as Parser exposing (Parser)


type Category
    = AquaticPollutionDependent
    | Assembly
    | Distribution
    | EndOfLife
    | Energy
    | Ingredient
    | Material
    | MaterialType Material
    | Packaging
    | PackagingType PackagingType
    | ProductMassDependent
    | TextileMaterial
    | Transform
    | Transport
    | TransportedCooled
    | Use
    | WasteTreatment


type Material
    = Aluminium
    | BatteryAlkaline
    | BatteryCellLFP
    | BatteryCellNMC622
    | BatteryCellNMC811
    | Cereals
    | Composites
    | Containerboard
    | Copper
    | Dairy
    | Eggs
    | FerrousMetal
    | FishAndShellfish
    | FruitsAndVegetables
    | Glass
    | HDPE
    | LDPE
    | Legumes
    | Offal
    | OrganicFibers
    | OtherFoodItems
    | OtherMaterial
    | PET
    | PP
    | PWB
    | Poultry
    | PurFoam
    | RedMeats
    | RigidPlastics
    | Rubber
    | SyntheticFibers
    | Wood


type PackagingType
    = Bag
    | Bottle
    | Box
    | Case
    | Flask
    | Jar
    | OtherPackaging
    | Pack
    | Sheet
    | Tray


{-| A dict where keys are typed as `Material`
-}
type alias MaterialDict a =
    AnyDict String Material a


decodeMaterialDict : Decoder a -> Decoder (MaterialDict a)
decodeMaterialDict =
    AnyDict.decode_ (\key _ -> materialTypeFromString key) materialTypeToString


decodeList : Decoder (List Category)
decodeList =
    Decode.string
        |> Decode.andThen (fromString >> DE.fromResult)
        |> Decode.list


encode : Category -> Encode.Value
encode =
    toString >> Encode.string


fromString : String -> Result String Category
fromString string =
    case string of
        "aquaticPollutionDependent" ->
            Ok AquaticPollutionDependent

        "assembly" ->
            Ok Assembly

        "distribution" ->
            Ok Distribution

        "end-of-life" ->
            Ok EndOfLife

        "energy" ->
            Ok Energy

        "ingredient" ->
            Ok Ingredient

        "material" ->
            Ok Material

        "packaging" ->
            Ok Packaging

        "productmassdependent" ->
            Ok ProductMassDependent

        "textile_material" ->
            Ok TextileMaterial

        "transformation" ->
            Ok Transform

        "transport" ->
            Ok Transport

        "transported_cooled" ->
            Ok TransportedCooled

        "use" ->
            Ok Use

        "waste treatment" ->
            Ok WasteTreatment

        _ ->
            if String.startsWith "material_type:" string then
                string
                    |> String.dropLeft 14
                    |> materialTypeFromString
                    |> Result.map MaterialType

            else if String.startsWith "packaging_type:" string then
                string
                    |> String.dropLeft 15
                    |> packagingTypeFromString
                    |> Result.map PackagingType

            else
                Err <| "Catégorie de procédé invalide: " ++ string


materialTypeFromString : String -> Result String Material
materialTypeFromString string =
    case string of
        "aluminium" ->
            Ok Aluminium

        "battery_cell_nmc811" ->
            Ok BatteryCellNMC811

        "battery_cell_nmc622" ->
            Ok BatteryCellNMC622

        "battery_cell_lfp" ->
            Ok BatteryCellLFP

        "battery_alkaline" ->
            Ok BatteryAlkaline

        "composites" ->
            Ok Composites

        "containerboard" ->
            Ok Containerboard

        "copper" ->
            Ok Copper

        "ferrous_metals" ->
            Ok FerrousMetal

        "glass" ->
            Ok Glass

        "hdpe" ->
            Ok HDPE

        "ldpe" ->
            Ok LDPE

        "organic_fibers" ->
            Ok OrganicFibers

        "other" ->
            Ok OtherMaterial

        "pet" ->
            Ok PET

        "pp" ->
            Ok PP

        "pur_foam" ->
            Ok PurFoam

        "pwb" ->
            Ok PWB

        "rigid_plastics" ->
            Ok RigidPlastics

        "rubber" ->
            Ok Rubber

        "synthetic_fibers" ->
            Ok SyntheticFibers

        "wood" ->
            Ok Wood

        "cereals" ->
            Ok Cereals

        "dairy" ->
            Ok Dairy

        "eggs" ->
            Ok Eggs

        "fish_and_shellfish" ->
            Ok FishAndShellfish

        "fruits_and_vegetables" ->
            Ok FruitsAndVegetables

        "legumes" ->
            Ok Legumes

        "offal" ->
            Ok Offal

        "other_food_items" ->
            Ok OtherFoodItems

        "poultry" ->
            Ok Poultry

        "red_meats" ->
            Ok RedMeats

        _ ->
            Err <| "Type de matière non supporté: " ++ string


materialTypeToLabel : Material -> String
materialTypeToLabel material =
    case material of
        Aluminium ->
            "Aluminium"

        BatteryAlkaline ->
            "Pile Alcaline"

        BatteryCellLFP ->
            "Cellule de batteries LFP"

        BatteryCellNMC622 ->
            "Cellule de batteries NMC622"

        BatteryCellNMC811 ->
            "Cellule de batteries NMC811"

        Cereals ->
            "Cereals"

        Composites ->
            "Composites"

        Containerboard ->
            "Carton"

        Copper ->
            "Cuivre"

        Dairy ->
            "Produits laitiers"

        Eggs ->
            "Œufs"

        FerrousMetal ->
            "Métaux ferreux"

        FishAndShellfish ->
            "Poissons et crustacées"

        FruitsAndVegetables ->
            "Fruits et légumes frais"

        Glass ->
            "Verre"

        HDPE ->
            "PEHD"

        LDPE ->
            "PEBD"

        Legumes ->
            "Legumes"

        Offal ->
            "Abats"

        OrganicFibers ->
            "Fibres organiques"

        OtherFoodItems ->
            "Divers ingrédients"

        OtherMaterial ->
            "Autre type de matière"

        PET ->
            "PET"

        PP ->
            "PP"

        PWB ->
            "Carte de circuit imprimé"

        Poultry ->
            "Volailles et viandes blanches"

        PurFoam ->
            "PUR"

        RedMeats ->
            "Viandes rouges"

        RigidPlastics ->
            "Plastiques rigides"

        Rubber ->
            "Caoutchouc"

        SyntheticFibers ->
            "Fibres synthétiques"

        Wood ->
            "Bois"


materialTypeToString : Material -> String
materialTypeToString material =
    case material of
        Aluminium ->
            "aluminium"

        BatteryAlkaline ->
            "battery_alkaline"

        BatteryCellLFP ->
            "battery_cell_lfp"

        BatteryCellNMC622 ->
            "battery_cell_nmc622"

        BatteryCellNMC811 ->
            "battery_cell_nmc811"

        Cereals ->
            "cereals"

        Composites ->
            "composites"

        Containerboard ->
            "containerboard"

        Copper ->
            "copper"

        Dairy ->
            "dairy"

        Eggs ->
            "eggs"

        FerrousMetal ->
            "ferrous_metals"

        FishAndShellfish ->
            "fish_and_shellfish"

        FruitsAndVegetables ->
            "fruits_and_vegetables"

        Glass ->
            "glass"

        HDPE ->
            "hdpe"

        LDPE ->
            "ldpe"

        Legumes ->
            "legumes"

        Offal ->
            "offal"

        OrganicFibers ->
            "organic_fibers"

        OtherFoodItems ->
            "other_food_items"

        OtherMaterial ->
            "other"

        PET ->
            "pet"

        PP ->
            "pp"

        PWB ->
            "pwb"

        Poultry ->
            "poultry"

        PurFoam ->
            "pur_foam"

        RedMeats ->
            "red_meats"

        RigidPlastics ->
            "rigid_plastics"

        Rubber ->
            "rubber"

        SyntheticFibers ->
            "synthetic_fibers"

        Wood ->
            "wood"


packagingTypeFromString : String -> Result String PackagingType
packagingTypeFromString string =
    case string of
        "bag" ->
            Ok Bag

        "bottle" ->
            Ok Bottle

        "box" ->
            Ok Box

        "case" ->
            Ok Case

        "flask" ->
            Ok Flask

        "jar" ->
            Ok Jar

        "other" ->
            Ok OtherPackaging

        "pack" ->
            Ok Pack

        "sheet" ->
            Ok Sheet

        "tray" ->
            Ok Tray

        _ ->
            Err <| "Type d’emballage non supporté\u{202F}: " ++ string


packagingTypeToString : PackagingType -> String
packagingTypeToString packagingType =
    case packagingType of
        Bag ->
            "bag"

        Bottle ->
            "bottle"

        Box ->
            "box"

        Case ->
            "case"

        Flask ->
            "flask"

        Jar ->
            "jar"

        OtherPackaging ->
            "other"

        Pack ->
            "pack"

        Sheet ->
            "sheet"

        Tray ->
            "tray"


packagingTypeToLabel : PackagingType -> String
packagingTypeToLabel packagingType =
    case packagingType of
        Bag ->
            "Sachet"

        Bottle ->
            "Bouteille"

        Box ->
            "Boîte"

        Case ->
            "Etui"

        Flask ->
            "Flacon"

        Jar ->
            "Pot & bocal"

        OtherPackaging ->
            "Autres"

        Pack ->
            "Lot"

        Sheet ->
            "Feuille"

        Tray ->
            "Barquette"


parseMaterialType : Parser (Result String Material -> a) a
parseMaterialType =
    Parser.custom "MATERIAL_TYPE" (materialTypeFromString >> Just)


toString : Category -> String
toString category =
    case category of
        AquaticPollutionDependent ->
            "aquaticPollutionDependent"

        Assembly ->
            "assembly"

        Distribution ->
            "distribution"

        EndOfLife ->
            "end-of-life"

        Energy ->
            "energy"

        Ingredient ->
            "ingredient"

        Material ->
            "material"

        MaterialType str ->
            "material_type:" ++ materialTypeToString str

        Packaging ->
            "packaging"

        PackagingType packagingType ->
            "packaging_type:" ++ packagingTypeToString packagingType

        ProductMassDependent ->
            "productmassdependent"

        TextileMaterial ->
            "textile_material"

        Transform ->
            "transformation"

        Transport ->
            "transport"

        TransportedCooled ->
            "transported_cooled"

        Use ->
            "use"

        WasteTreatment ->
            "waste treatment"


toLabel : Category -> String
toLabel category =
    case category of
        AquaticPollutionDependent ->
            "Pollution aquatique"

        Assembly ->
            "Assemblage"

        Distribution ->
            "Distribution"

        EndOfLife ->
            "Fin de vie"

        Energy ->
            "Énergie"

        Ingredient ->
            "Ingrédient"

        Material ->
            "Matériau"

        MaterialType str ->
            "Type de matériau:" ++ materialTypeToLabel str

        Packaging ->
            "Emballage"

        PackagingType packagingType ->
            "Type d’emballage:" ++ packagingTypeToLabel packagingType

        ProductMassDependent ->
            "Dépendant de la masse produit"

        TextileMaterial ->
            "Matériau textile"

        Transform ->
            "Transformation"

        Transport ->
            "Transport"

        TransportedCooled ->
            "Transport réfrigéré"

        Use ->
            "Utilisation"

        WasteTreatment ->
            "Traitement des déchets"
