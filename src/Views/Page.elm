module Views.Page exposing
    ( Config
    , errored
    , frame
    , loading
    , notFound
    )

import App
import Browser exposing (Document)
import Data.Env as Env
import Data.Notification as Notification exposing (Notification)
import Data.Sector as Sector exposing (GenericSector)
import Data.Session as Session
import Html exposing (..)
import Html.Attributes exposing (..)
import Html.Events exposing (..)
import Json.Decode as Decode
import Request.BackendHttp.Error as BackendError
import Request.Version as Version exposing (Version(..))
import Route
import Toast
import Views.Alert as Alert
import Views.Container as Container
import Views.Feedback as FeedbackView
import Views.Icon as Icon
import Views.Link as Link
import Views.Markdown as Markdown
import Views.Navigation as Navigation exposing (ActivePage(..), MenuLink(..))
import Views.Notice as Notice
import Views.Spinner as Spinner


type alias Config msg =
    { activePage : ActivePage
    , clientUrl : String
    , closeFeedbackModal : msg
    , currentVersion : Version
    , enabledSections : Session.EnabledSections
    , feedbackModalOpen : Bool
    , isAuthenticated : Bool
    , isSuperuser : Bool
    , mobileNavigationOpened : Bool
    , notifications : List Session.Notification
    , sectorMenuClose : msg
    , sectorMenuOpened : Bool
    , sectorMenuToggle : msg
    , termsAccepted : Bool
    , toMsg : App.Msg -> msg
    , tray : Toast.Tray Notification
    }


type NavigationPlacement
    = InHeader
    | InMobileMenu


getPageBody : Config msg -> List (Html msg) -> List (Html msg)
getPageBody ({ activePage, sectorMenuOpened } as config) content =
    let
        inertWhen opened =
            if opened then
                -- https://developer.mozilla.org/en-US/docs/Web/HTML/Reference/Global_attributes/inert
                [ attribute "inert" "true" ]

            else
                []
    in
    [ div (inertWhen sectorMenuOpened)
        [ stagingAlert config
        , newVersionAlert config
        ]
    , pageHeader config
    , if sectorMenuOpened then
        Navigation.backdrop config.sectorMenuClose

      else
        text ""
    , div (inertWhen sectorMenuOpened)
        [ commonNotices config.toMsg activePage
        , termsNotice config
        , if config.mobileNavigationOpened then
            mobileNavigationView config

          else
            text ""
        , main_ [ class "PageContent bg-white highcharts-light" ]
            [ -- general static notifications
              notificationListView config

            -- pop up notifications
            , toastListView config
            , div
                [ if activePage == Home then
                    class ""

                  else
                    class "pt-2 pt-sm-5"
                ]
                content
            ]
        , pageFooter config
        ]
    ]


frame : Config msg -> ( String, List (Html msg) ) -> Document msg
frame config ( title, content ) =
    { body = getPageBody config content
    , title = title ++ " | Ecobalyse"
    }
        |> withFeedbackModal config


termsNotice : Config msg -> Html msg
termsNotice config =
    if config.isAuthenticated && not config.termsAccepted then
        Notice.warn
            [ """Attention, vous êtes connecté mais n’avez pas accepté les conditions d’utilisation ecoinvent, vous privant ainsi
                 de **l’accès aux impacts détaillés** (changement climatique, consommation d'eau, etc). **Vous pouvez
                 les lire et les accepter depuis [votre espace personnel]({url}).**"""
                |> String.replace "{url}" (Route.toString Route.Auth)
                |> Markdown.simple []
            ]

    else
        text ""


commonNotices : (App.Msg -> msg) -> ActivePage -> Html msg
commonNotices msg activePage =
    case activePage of
        Food ->
            Notice.info
                [ Icon.info
                , Markdown.simple [] "**Méthodologie stabilisée.** Calculette en cours de développement"
                ]

        Generic genericPage ->
            commonNoticesForGeneric genericPage

        TextileSimulator ->
            Notice.info
                [ Icon.info
                , Markdown.simple []
                    """**Cette version est en cours de développement.** La version réglementaire est la v7.0.0.
                    """

                -- bypass the regular routing system to perform a full load to the stable version webapp
                , button
                    [ type_ "button"
                    , class "btn btn-link p-0 m-0"
                    , onClick <| msg <| App.LoadUrl (Env.stableTextileVersionPath ++ "#/textile/simulator")
                    , class "ms-1"
                    ]
                    [ text "Accéder à la version réglementaire" ]
                ]

        _ ->
            text ""


commonNoticesForGeneric : GenericSector -> Html msg
commonNoticesForGeneric genericPage =
    case genericPage of
        Sector.Apparel ->
            Notice.info
                [ Icon.info
                , Markdown.simple [] "**Cette version est en cours de développement.** Elle est réservée à des beta-testeurs."
                ]

        Sector.Food2 ->
            Notice.info
                [ Icon.info
                , Markdown.simple [] "**Méthodologie stabilisée. Cette version de la calculette remplacera à terme la version initiale.**"
                , """Contribuez via notre [forum utilisateur](https://chat.ecobalyse.fr/ecobalyse/channels/02_alimentaire_general).""" |> Markdown.simple []
                ]

        Sector.Furniture ->
            Notice.info
                [ Icon.info
                , Markdown.simple [] "**Cette version est en cours de développement.** Elle est réservée à des beta-testeurs."
                ]

        Sector.Object ->
            Notice.info
                [ Icon.info
                , Markdown.simple [] "**Cette version est en cours de développement.**"
                , """Contribuez via notre [forum utilisateur](https://chat.ecobalyse.fr/ecobalyse/channels/41_ameublement)"""
                    |> Markdown.simple []
                ]

        Sector.Veli ->
            Notice.info
                [ Icon.info
                , Markdown.simple [] "**Cette version est en cours de développement.** Elle est réservée à des beta-testeurs."
                ]


notificationToAlertLevel : Notification.Level -> Alert.Level
notificationToAlertLevel level =
    case level of
        Notification.Error ->
            Alert.Danger

        Notification.Info ->
            Alert.Info

        Notification.Success ->
            Alert.Success

        Notification.Warning ->
            Alert.Warning


toastListView : Config msg -> Html msg
toastListView ({ toMsg, tray } as config) =
    Toast.config (App.ToastMsg >> toMsg)
        |> Toast.withTrayAttributes [ class "ToastTray" ]
        |> Toast.withTransitionAttributes [ class "fade" ]
        |> Toast.render (viewToast config) tray


viewToast : Config msg -> List (Attribute msg) -> Toast.Info Notification -> Html msg
viewToast { toMsg } attributes { content, id } =
    Alert.simple
        { attributes = attributes ++ [ class "Toast" ]
        , close = Just (toMsg <| App.ToastMsg <| Toast.exit id)
        , content =
            [ content.message
                |> Markdown.simple [ class "mb-1" ]
            ]
        , level = notificationToAlertLevel content.level
        , title = content.title
        }


isStaging : String -> Bool
isStaging clientUrl =
    String.contains "ecobalyse-pr" clientUrl || String.contains "staging-ecobalyse" clientUrl


stagingAlert : Config msg -> Html msg
stagingAlert { clientUrl, toMsg } =
    if isStaging clientUrl then
        div [ class "StagingAlert d-block d-sm-flex justify-content-center align-items-center mt-3" ]
            [ text "Vous êtes sur un environnement de recette. "
            , button
                [ type_ "button"
                , class "btn btn-link"
                , onClick (toMsg <| App.LoadUrl "https://ecobalyse.beta.gouv.fr/")
                ]
                [ text "Retourner vers l'environnement de production" ]
            ]

    else
        text ""


newVersionAlert : Config msg -> Html msg
newVersionAlert { currentVersion, toMsg } =
    case currentVersion of
        Version.NewerVersion _ { tag } ->
            div [ class "NewVersionAlert d-block align-items-center" ]
                [ case tag of
                    Just version ->
                        text <| "La nouvelle version " ++ version ++ " de l'application est disponible."

                    Nothing ->
                        text "Une nouvelle version de l'application est disponible."
                , button
                    [ type_ "button"
                    , class "btn btn-outline-primary"
                    , onClick (toMsg App.ReloadPage)
                    ]
                    [ text "Mettre à jour" ]
                ]

        _ ->
            text ""


mainNavigation : Session.EnabledSections -> List (MenuLink msg)
mainNavigation enabledSections =
    [ Internal [ text "Accueil" ] Route.Home Home
    , SectorMenu
    , Internal [ text "Explorateur" ] (Navigation.exploreRoute enabledSections) Explore
    , Internal [ text "API" ] Route.Api Api
    , MailTo "Contact" Env.contactEmail
    ]


secondaryNavigation : List (MenuLink msg)
secondaryNavigation =
    [ Internal [ text "Dernières mises à jour" ] (Route.Editorial "maj") (Editorial "maj")
    , Internal [ text "Statistiques" ] Route.Stats Stats
    , External "Documentation" Env.gitbookUrl
    , External "Communauté" Env.communityUrl
    , External "Code source" Env.githubUrl
    , External "CGU" Env.cguUrl
    ]


headerNavigation : Session.EnabledSections -> List (MenuLink msg)
headerNavigation enabledSections =
    mainNavigation enabledSections
        ++ [ External "Communauté" Env.communityUrl
           , External "Documentation" Env.gitbookUrl
           ]


mobileNavigation : Config msg -> List (MenuLink msg)
mobileNavigation { enabledSections, isAuthenticated } =
    mainNavigation enabledSections
        ++ [ External "Documentation" Env.gitbookUrl
           , External "Communauté" Env.communityUrl
           , MailTo "Contact" Env.contactEmail
           , Internal
                (if isAuthenticated then
                    [ text "Mon compte" ]

                 else
                    [ text "Connexion ou inscription" ]
                )
                Route.Auth
                Auth
           ]


legalNavigation : List (MenuLink msg)
legalNavigation =
    [ Internal [ text "Accessibilité\u{00A0}: non conforme" ] (Route.Editorial "accessibilité") (Editorial "accessibilité")
    , Internal [ text "Mentions légales" ] (Route.Editorial "mentions-légales") (Editorial "mentions-légales")
    , Internal [ text "Politique de confidentialité" ] (Route.Editorial "politique-de-confidentialite") (Editorial "politique-de-confidentialite")
    , MailTo "Contact" Env.contactEmail
    ]


pageFooter : Config msg -> Html msg
pageFooter ({ clientUrl } as config) =
    let
        makeLink link =
            case link of
                External label url ->
                    Just <|
                        Link.external [ class "text-decoration-none", href url ]
                            [ text label ]

                Internal label route _ ->
                    Just <|
                        Link.internal [ class "text-decoration-none", Route.href route ]
                            label

                MailTo label email ->
                    Just <|
                        a [ class "text-decoration-none", href <| "mailto:" ++ email ]
                            [ text label ]

                SectorMenu ->
                    Nothing
    in
    footer
        (class "Footer"
            :: -- Add bottom padding to avoid StagingAlert to hide the version details
               (if isStaging clientUrl then
                    [ class "pb-5" ]

                else
                    []
               )
        )
        [ div [ class "FooterNavigation" ]
            [ Container.centered []
                [ div [ class "row" ]
                    [ div [ class "col-6 col-sm-4 col-md-3 col-lg-2" ]
                        [ mainNavigation config.enabledSections
                            |> List.filterMap makeLink
                            |> List.map (List.singleton >> li [])
                            |> ul [ class "list-unstyled" ]
                        ]
                    , div [ class "col-6 col-sm-4 col-md-3 col-lg-2" ]
                        [ secondaryNavigation
                            |> List.filterMap makeLink
                            |> List.map (List.singleton >> li [])
                            |> ul [ class "list-unstyled" ]
                        ]
                    ]
                ]
            ]
        , Container.centered
            [ class "d-flex flex-wrap justify-content-center justify-content-sm-between align-items-center gap-3"
            ]
            [ a [ class "FooterBrand py-3", href "https://www.ecologie.gouv.fr/" ]
                [ img
                    [ class "FooterLogo"
                    , alt "Ministère de la Transition écologique et de la Cohésion des Territoires"
                    , src "img/logo_mte.svg"
                    , style "width" "201px"
                    , style "height" "135px"
                    , style "aspect-ratio" "auto 201 / 135"
                    ]
                    []
                ]
            , a [ class "FooterBrand py-3", href "https://www.ademe.fr/" ]
                [ img
                    [ class "FooterLogo"
                    , alt "Ademe"
                    , src "img/logo_ademe.svg"
                    , style "height" "120px"
                    , style "aspect-ratio" "auto 79.41 / 93.61"
                    ]
                    []
                ]
            , div [ class "d-flex justify-content-end align-items-center gap-4 mt-2" ]
                [ Link.external [ class "FooterInstitutionLink", href "https://www.ademe.fr/" ]
                    [ text "ademe.fr" ]
                , Link.external [ class "FooterInstitutionLink", href Env.betagouvUrl ]
                    [ text "beta.gouv.fr" ]
                , Link.external [ class "FooterInstitutionLink", href "https://www.ecologie.gouv.fr/fabrique-numerique" ]
                    [ text "Fabrique Numérique" ]
                , Link.external [ class "FooterInstitutionLink", href "https://www.economie.gouv.fr/plan-de-relance" ]
                    [ text "France Relance" ]
                ]
            ]
        , Container.centered []
            [ legalNavigation
                |> List.filterMap makeLink
                |> List.map (List.singleton >> li [])
                |> List.intersperse (li [ attribute "aria-hidden" "true", class "text-muted" ] [ text "|" ])
                |> ul [ class "FooterLegal d-flex justify-content-start flex-wrap gap-2 list-unstyled mt-3 pt-2 border-top" ]
            , div [ class "d-flex align-items-center gap-1 fs-9 mb-2" ]
                [ versionLink config.currentVersion
                , text "\u{00A0}|\u{00A0}"
                , Link.external [ href Env.githubUrl ] [ text "technical changelog" ]
                ]
            ]
        ]


versionLink : Version -> Html msg
versionLink version =
    case version of
        Version versionData ->
            let
                displayLink url linkText =
                    Link.external
                        [ class "text-decoration-none"
                        , href url
                        ]
                        [ text <| "Version\u{00A0}: " ++ linkText ]
            in
            displayLink (Env.githubUrl ++ "/commit/" ++ versionData.hash) versionData.hash

        _ ->
            text ""


sectorMenuConfig : Config msg -> Navigation.Config msg
sectorMenuConfig { activePage, enabledSections, sectorMenuClose, sectorMenuOpened, sectorMenuToggle } =
    { activePage = activePage
    , close = sectorMenuClose
    , enabledSections = enabledSections
    , opened = sectorMenuOpened
    , toggle = sectorMenuToggle
    }


pageHeader : Config msg -> Html msg
pageHeader ({ activePage, sectorMenuOpened, toMsg } as config) =
    header
        [ class "Header shadow-sm"
        , classList
            [ ( "mb-2", activePage /= Home )
            , ( "position-relative z-index-fixed", sectorMenuOpened )
            ]
        , attribute "role" "banner"
        ]
        [ div [ class "MobileMenuButton" ]
            [ button
                [ type_ "button"
                , class "d-inline-block d-sm-none btn m-0 p-0"
                , attribute "aria-label" "Ouvrir la navigation"
                , title "Ouvrir la navigation"
                , onClick (toMsg App.OpenMobileNavigation)
                ]
                [ span [ class "fs-3" ] [ Icon.ham ] ]
            ]
        , Container.centered [ class "d-flex justify-content-between align-items-center gap-2" ]
            [ a
                [ class "HeaderBrand text-decoration-none d-flex align-items-center gap-3 gap-sm-5 pe-3"
                , attribute "data-testid" "header-brand"

                -- Note: this class makes Dashlord understand DSFR guidelines are implemented
                -- https://dashlord.mte.incubateur.net/dashlord/url/ecobalyse-beta-gouv-fr/best-practices/#dsfr
                , class "fr-header__brand"
                , Route.href Route.Home
                ]
                [ img [ class "HeaderLogo", alt "République Française", src "img/republique-francaise.svg" ] []
                , h1 [ class "HeaderTitle" ]
                    [ img [ class "HeaderSubLogo", alt "BetaGouv", src "img/logo_betagouv.jpg" ] []
                    , text "Ecobalyse"
                    ]
                ]
            , div [ class "HeaderAuthLink flex-fill" ]
                [ a
                    [ class "d-none d-sm-block flex-fill text-end"
                    , Route.href Route.Auth
                    , attribute "data-testid" "auth-link"
                    ]
                    [ if config.isAuthenticated then
                        text "Mon compte"

                      else
                        text "Connexion ou inscription"
                    ]
                ]
            ]
        , Container.fluid [ class "border-top position-relative" ]
            [ div [ class "container" ]
                [ nav
                    [ class "text-end text-sm-start"
                    , attribute "role" "navigation"
                    , attribute "aria-label" "Menu principal"
                    ]
                    [ headerNavigation config.enabledSections
                        |> List.map (viewNavigationElement InHeader config)
                        |> div [ class "HeaderNavigation d-none d-sm-flex navbar-nav flex-row overflow-auto" ]
                    ]
                ]
            , if config.sectorMenuOpened then
                Navigation.sectorMenuPanel (sectorMenuConfig config)

              else
                text ""
            ]
        ]


viewNavigationElement : NavigationPlacement -> Config msg -> MenuLink msg -> Html msg
viewNavigationElement placement ({ activePage } as config) link =
    case link of
        External label url ->
            Link.external [ class "nav-link link-external-muted", href url ]
                [ text label ]

        Internal label route page ->
            Link.internal
                (class "nav-link"
                    :: classList [ ( "active", page == activePage ) ]
                    :: Route.href route
                    :: (if page == activePage then
                            [ attribute "aria-current" "page" ]

                        else
                            []
                       )
                )
                label

        MailTo label email ->
            a [ class "nav-link", href <| "mailto:" ++ email ] [ text label ]

        SectorMenu ->
            case placement of
                InHeader ->
                    Navigation.desktopSectorMenu (sectorMenuConfig config)

                InMobileMenu ->
                    Navigation.mobileSectorMenu (sectorMenuConfig config)


notificationListView : Config msg -> Html msg
notificationListView ({ notifications } as config) =
    case notifications of
        [] ->
            text ""

        notifs ->
            notifs
                |> List.map (notificationView config)
                |> Container.centered [ class "bg-white pt-3" ]


notificationView : Config msg -> Session.Notification -> Html msg
notificationView { clientUrl, toMsg } notification =
    let
        closeNotification =
            toMsg <| App.CloseNotification notification
    in
    case notification of
        Session.BackendError backendError ->
            let
                default =
                    backendError |> Alert.backendError clientUrl (Just closeNotification)
            in
            case backendError of
                BackendError.BadStatus { detail, statusCode, title } ->
                    if statusCode == 409 && String.contains "user already exists" detail then
                        Alert.simple
                            { attributes = []
                            , close = Just closeNotification
                            , content = [ text "Un compte associé à cette adresse email existe déjà." ]
                            , level = Alert.Warning
                            , title = Just "Compte utilisateur existant"
                            }
                        -- Note: despite the message, there's no "password" involved, just an expired magic link

                    else if statusCode == 403 && (title |> Maybe.map (String.contains "already used") |> Maybe.withDefault False) then
                        Alert.simple
                            { attributes = []
                            , close = Just closeNotification
                            , content =
                                [ text """Ce lien d'authentification à usage unique a déjà été utilisé.
                                          Vous pouvez en redemander un nouveau via le formulaire de connexion ci-dessous."""
                                ]
                            , level = Alert.Warning
                            , title = Just "Lien d'identification expiré"
                            }

                    else
                        default

                _ ->
                    default

        Session.GenericError title message ->
            Alert.simple
                { attributes = []
                , close = Just closeNotification
                , content = [ Markdown.simple [ class "mb-1" ] message ]
                , level = Alert.Danger
                , title = Just title
                }

        Session.StoreDecodingError decodeError ->
            Alert.simple
                { attributes = []
                , close = Nothing
                , content =
                    [ p [ class "fw-bold mb-2" ] [ text "Vos précédente session n'a pas pu être récupérée et doit être réinitialisée." ]
                    , p [ class "fs-7 d-flex align-items-baseline gap-1" ]
                        [ text "ⓘ Cela se produit généralement lorsque de nouvelles fonctionnalités ou correctifs appliqués introduisent des incompatibilités avec le format de ces données."
                        ]
                    , p []
                        [ button
                            [ class "btn btn-primary"
                            , onClick (toMsg App.ResetSessionStore)
                            ]
                            [ text "D’accord, réinitialiser la session" ]
                        ]
                    , details [ class "fs-8" ]
                        [ summary [] [ text "Afficher les détails techniques de l'erreur" ]
                        , pre [ class "card p-2 mt-2 bg-light" ]
                            [ code [] [ text <| Decode.errorToString decodeError ] ]
                        ]
                    ]
                , level = Alert.Info
                , title = Just "Problème de récupération de la session"
                }


errored : String -> Html msg
errored error =
    Container.centered [ class "pb-5" ]
        [ h1 [ class "mb-3" ] [ text "Erreur" ]
        , Alert.simple
            { attributes = []
            , close = Nothing
            , content = [ text error ]
            , level = Alert.Danger
            , title = Nothing
            }
        , a [ Route.href Route.Home ] [ text "Retour à l'accueil" ]
        ]


notFound : Html msg
notFound =
    Container.centered [ class "pb-5" ]
        [ h1 [ class "mb-3" ] [ text "Page non trouvée" ]
        , p [] [ text "La page que vous avez demandé n'existe pas." ]
        , a [ Route.href Route.Home ] [ text "Retour à l'accueil" ]
        ]


loading : Maybe { loaded : Int, total : Int } -> Html msg
loading progress =
    Container.centered [ class "pb-5" ]
        [ Spinner.view progress
        ]


mobileNavigationView : Config msg -> Html msg
mobileNavigationView ({ toMsg } as config) =
    div []
        [ div
            [ class "offcanvas offcanvas-start show"
            , style "visibility" "visible"
            , id "navigation"
            , attribute "tabindex" "-1"
            , attribute "aria-labelledby" "navigationLabel"
            , attribute "arial-modal" "true"
            , attribute "role" "dialog"
            ]
            [ div [ class "offcanvas-header" ]
                [ h3 [ class "h5 offcanvas-title", id "navigationLabel" ]
                    [ text "Navigation" ]
                , button
                    [ type_ "button"
                    , class "btn-close text-reset"
                    , attribute "aria-label" "Close"
                    , onClick <| toMsg App.CloseMobileNavigation
                    ]
                    []
                ]
            , div [ class "offcanvas-body" ]
                [ mobileNavigation config
                    |> List.map (viewNavigationElement InMobileMenu config)
                    |> div [ class "MobileNavigation nav nav-pills flex-column" ]
                , h4 [ class "h6 mt-3" ] [ text "Versions" ]
                , versionLink config.currentVersion
                ]
            ]
        , div [ class "offcanvas-backdrop fade show" ] []
        ]


withFeedbackModal : Config msg -> Document msg -> Document msg
withFeedbackModal config ({ body } as document) =
    { document
        | body =
            body
                ++ (if config.feedbackModalOpen then
                        [ FeedbackView.view config.closeFeedbackModal ]

                    else
                        []
                   )
    }
