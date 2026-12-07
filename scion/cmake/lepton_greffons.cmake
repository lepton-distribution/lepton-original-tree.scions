# lepton_greffons.cmake — manifestes de greffons lepton-greffon.json (GRF-2, BLD-2, FIC-4, CFG-3).
#
# Un manifeste par greffon, dans son répertoire de destination sous sys/root/src (destination
# vide : sys/root/src lui-même, greffon noyau). La racine scion/ est commune à tous les greffons
# du trunk : un manifeste à cet endroit y entrerait en conflit (scion refuse deux feuilles au même
# chemin). Schéma : schemas/greffon.schema.json de lepton-tools ; CMake ne contrôle que les champs
# qu'il utilise, la validation complète relève de check-jsonschema.
#
# Lecture (toute configuration, à l'inclusion) : découverte dans le trunk, champs obligatoires et
# types contrôlés, FATAL_ERROR citant le fichier. Résultat : LEPTON_GREFFONS (noms) et
# LEPTON_GREFFON_<nom>_<CHAMP>.
#
# Carte (lepton_greffons_carte, avant le micro-noyau, ENV-6) : le BSP dont le nom est LEPTON_BOARD
# et sa famille (GRF-3) donnent les variables de carte (script de liens, fréquence, en-tête de
# configuration noyau, machine QEMU, démarrage de carte, vecteurs et remplaçants forts) ; leurs
# options publiques vont sur lepton_options (PA-7 R7 : le noyau en dépend sans dépendre de la
# carte) ; contrôles : cœur = LEPTON_CPU, cœur couvert par la famille, ABI imposée. Les autres
# manifestes de type famille ou bsp du trunk sont lus et ignorés.
#
# Application (presets croisés, lepton_greffons_appliquer) :
# - greffon noyau : ses bibliothèques sont définies par son CMakeLists.txt (BLD-1) ; options de
#   portée publique → lepton_options (tous les greffons dépendent du noyau), privée → sources
#   de kernel, lib, sbin, bin, kernel_demarrage, relevées avant l'ajout de celles des greffons ;
# - autre greffon : fichiers .c et .S des répertoires `sources` (file(GLOB … CONFIGURE_DEPENDS)),
#   ou fichier désigné par un élément de `sources` (PA-7 Q2), hors fichiers liés comme objets
#   (démarrage, vecteurs, remplaçants forts), ajoutés à la bibliothèque `bibliotheque`, créée si absente et alors ajoutée au groupe d'édition
#   de liens (LEPTON_GREFFONS_BIBLIOTHEQUES) ; options de portée privée → sources du greffon,
#   publique → sources du greffon et des greffons qui en dépendent (propriétés de source, visibles
#   dans compile_commands.json) ; famille et BSP : publique déjà sur lepton_options.
# Répertoires d'inclusion (`inclusions`, PA-7 Q1) : relatifs à sys/root/src, mêmes portées.
# Options configurables (`options`) : définition <nom>=<valeur> (booléen : 1 ou 0 ; chaîne entre
# guillemets, « " » et « \ » échappés : la chaîne C est celle du JSON ; « ; », « # » et saut de
# ligne refusés, non transmissibles par une définition de compilation) dans la portée déclarée. Valeur : variable de cache LEPTON_OPTION_<greffon>_<NOM> si
# elle est définie (valeur fixée par la graine, reportée dans les presets par lepton generate,
# CFG-4), sinon défaut du manifeste ; l'une et l'autre contrôlées contre le type, les bornes et
# les valeurs déclarés (FATAL_ERROR). Variable LEPTON_OPTION_* sans option correspondante :
# avertissement (reste possible dans un cache après retrait de la graine).
#
# Tests (lepton_greffons_tests, presets croisés, après components/firmware ; TST-2, PA-41 d'ENV-27) :
# champ `tests` = répertoire relatif à la destination contenant un CMakeLists.txt, ajouté par
# add_subdirectory pour chaque greffon actif (mêmes règles que lepton_greffons_appliquer), noyau
# exclu (ses tests restent déclarés par ses composants). Ce CMakeLists.txt déclare ses tests par
# lepton_greffon_test ; types QEMU (LEPTON_QEMU_MACHINE, fixture kal_t0) et carte
# (LEPTON_BOARD_SERIAL_PORT, fixture board_t0).

set(LEPTON_MANIFESTE_GREFFON lepton-greffon.json)
set(LEPTON_OPTION_PREFIXE LEPTON_OPTION_)
set(LEPTON_GREFFON_TYPES noyau famille bsp application bibliotheque)

function(_lepton_manifeste_erreur fichier texte)
  message(FATAL_ERROR "manifeste ${fichier} : ${texte}")
endfunction()

# _lepton_json(<sortie> <STRING|ARRAY|OBJECT|NUMBER|BOOLEAN> <json> <fichier> <clé>...)
# Valeur du champ (tableau : liste CMake de ses éléments textuels, l'élément vide devenant « . »,
# chemin du répertoire de destination lui-même) ; champ absent : <sortie> vide et <sortie>_ABSENT
# vrai ; type différent : erreur.
function(_lepton_json sortie type json fichier)
  string(JSON t ERROR_VARIABLE err TYPE "${json}" ${ARGN})
  if(err)
    set(${sortie} "" PARENT_SCOPE)
    set(${sortie}_ABSENT TRUE PARENT_SCOPE)
    return()
  endif()
  list(JOIN ARGN "." champ)
  if(NOT t STREQUAL type)
    _lepton_manifeste_erreur(${fichier} "champ « ${champ} » : ${type} attendu, ${t} trouvé")
  endif()
  if(type STREQUAL "ARRAY")
    set(valeurs)
    string(JSON n LENGTH "${json}" ${ARGN})
    if(n GREATER 0)
      math(EXPR dernier "${n} - 1")
      foreach(i RANGE ${dernier})
        string(JSON ti TYPE "${json}" ${ARGN} ${i})
        if(NOT ti STREQUAL "STRING")
          _lepton_manifeste_erreur(${fichier} "champ « ${champ} » : texte attendu à l'indice ${i}")
        endif()
        string(JSON v GET "${json}" ${ARGN} ${i})
        if(v STREQUAL "")
          set(v .)
        endif()
        list(APPEND valeurs "${v}")
      endforeach()
    endif()
    set(${sortie} "${valeurs}" PARENT_SCOPE)
  else()
    string(JSON v GET "${json}" ${ARGN})
    set(${sortie} "${v}" PARENT_SCOPE)
  endif()
  set(${sortie}_ABSENT FALSE PARENT_SCOPE)
endfunction()

# _lepton_option_controle(<fichier> <origine> <type> <valeur> <min> <max> <valeurs>) : refuse
# (FATAL_ERROR) une valeur d'option étrangère au type, hors des bornes ou des valeurs (CFG-4).
function(_lepton_option_controle fichier origine type valeur min max valeurs)
  if(type STREQUAL "booleen")
    string(TOUPPER "${valeur}" v)
    if(NOT v MATCHES "^(1|0|ON|OFF|YES|NO|TRUE|FALSE|Y|N)$")
      _lepton_manifeste_erreur(${fichier} "${origine} : « ${valeur} » n'est pas un booléen")
    endif()
  elseif(type STREQUAL "entier")
    if(NOT valeur MATCHES "^-?[0-9]+$")
      _lepton_manifeste_erreur(${fichier} "${origine} : « ${valeur} » n'est pas un entier")
    endif()
    if((NOT min STREQUAL "" AND valeur LESS min) OR (NOT max STREQUAL "" AND valeur GREATER max))
      _lepton_manifeste_erreur(${fichier} "${origine} : ${valeur} hors des bornes [${min}, ${max}]")
    endif()
  elseif(type STREQUAL "enumeration")
    if(NOT valeur IN_LIST valeurs)
      list(JOIN valeurs ", " admises)
      _lepton_manifeste_erreur(${fichier} "${origine} : « ${valeur} » absent des valeurs (${admises})")
    endif()
  elseif(type STREQUAL "chaine")
    if(valeur MATCHES "[;#\n\r]")
      _lepton_manifeste_erreur(${fichier} "${origine} : « ${valeur} » : « ; », « # » et saut de ligne "
        "non transmissibles par une définition de compilation")
    endif()
  endif()
endfunction()

# _lepton_greffon_lire(<fichier>) : lit un manifeste, pose LEPTON_GREFFON_<nom>_* et ajoute le
# nom à LEPTON_GREFFONS (portée de l'appelant).
function(_lepton_greffon_lire fichier)
  # manifeste modifié → reconfiguration (CONFIGURE_DEPENDS du GLOB ne suit que la liste des fichiers)
  set_property(DIRECTORY ${CMAKE_SOURCE_DIR} APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS ${fichier})
  file(READ ${fichier} json)
  string(JSON t ERROR_VARIABLE err TYPE "${json}")
  if(err OR NOT t STREQUAL "OBJECT")
    _lepton_manifeste_erreur(${fichier} "objet JSON attendu ${err}")
  endif()
  foreach(champ nom type version destination)
    _lepton_json(${champ} STRING "${json}" ${fichier} ${champ})
    if(${champ}_ABSENT)
      _lepton_manifeste_erreur(${fichier} "champ obligatoire « ${champ} » absent")
    endif()
  endforeach()
  if(NOT type IN_LIST LEPTON_GREFFON_TYPES)
    _lepton_manifeste_erreur(${fichier} "type « ${type} » inconnu (${LEPTON_GREFFON_TYPES})")
  endif()
  if(nom IN_LIST LEPTON_GREFFONS)
    _lepton_manifeste_erreur(${fichier}
      "nom « ${nom} » déjà déclaré par ${LEPTON_GREFFON_${nom}_FICHIER}")
  endif()
  get_filename_component(rep ${fichier} DIRECTORY)
  file(RELATIVE_PATH emplacement ${LEPTON_SRC} ${rep})
  if(NOT destination STREQUAL emplacement)
    _lepton_manifeste_erreur(${fichier}
      "destination « ${destination} » différente de l'emplacement du manifeste « ${emplacement} »")
  endif()

  _lepton_json(bibliotheque STRING "${json}" ${fichier} bibliotheque)
  _lepton_json(sources ARRAY "${json}" ${fichier} sources)
  if(NOT type STREQUAL "noyau" AND bibliotheque_ABSENT)
    _lepton_manifeste_erreur(${fichier} "champ obligatoire « bibliotheque » absent")
  endif()
  if(type MATCHES "^(application|bibliotheque)$" AND sources_ABSENT)
    _lepton_manifeste_erreur(${fichier} "champ obligatoire « sources » absent")
  endif()
  _lepton_json(dependances ARRAY "${json}" ${fichier} dependances)
  foreach(portee privee publique)
    _lepton_json(${portee}_definitions ARRAY "${json}" ${fichier} compilation ${portee} definitions)
    _lepton_json(${portee}_drapeaux ARRAY "${json}" ${fichier} compilation ${portee} drapeaux)
    _lepton_json(${portee}_inclusions ARRAY "${json}" ${fichier} compilation ${portee} inclusions)
  endforeach()
  # famille et BSP (GRF-3) ; frequence_cpu : nombre JSON
  _lepton_json(coeurs ARRAY "${json}" ${fichier} coeurs)
  _lepton_json(vecteurs ARRAY "${json}" ${fichier} vecteurs)
  _lepton_json(remplacants_forts ARRAY "${json}" ${fichier} remplacants_forts)
  _lepton_json(demarrage ARRAY "${json}" ${fichier} demarrage)
  _lepton_json(openocd ARRAY "${json}" ${fichier} openocd)
  _lepton_json(openocd_cible ARRAY "${json}" ${fichier} openocd_cible)   # EP-5 : cible seule
  string(JSON t ERROR_VARIABLE err TYPE "${json}" sonde)                 # GRF-3 : texte ou liste (EP-5)
  if(err)
    set(sonde)
  elseif(t STREQUAL "ARRAY")
    _lepton_json(sonde ARRAY "${json}" ${fichier} sonde)
  else()
    _lepton_json(sonde STRING "${json}" ${fichier} sonde)
  endif()
  foreach(champ famille coeur abi_flottante entete_config_noyau script_liens)
    _lepton_json(${champ} STRING "${json}" ${fichier} ${champ})
  endforeach()
  _lepton_json(frequence_cpu NUMBER "${json}" ${fichier} frequence_cpu)
  _lepton_json(qemu_machine STRING "${json}" ${fichier} qemu machine)
  _lepton_json(tests STRING "${json}" ${fichier} tests)

  string(JSON t ERROR_VARIABLE err TYPE "${json}" options)
  if(NOT err)
    if(NOT t STREQUAL "ARRAY")
      _lepton_manifeste_erreur(${fichier} "champ « options » : ARRAY attendu, ${t} trouvé")
    endif()
    string(JSON n LENGTH "${json}" options)
    if(n GREATER 0)
      math(EXPR dernier "${n} - 1")
      foreach(i RANGE ${dernier})
        foreach(champ nom type portee)
          _lepton_json(option_${champ} STRING "${json}" ${fichier} options ${i} ${champ})
          if(option_${champ}_ABSENT)
            _lepton_manifeste_erreur(${fichier} "options[${i}] : champ obligatoire « ${champ} » absent")
          endif()
        endforeach()
        set(option_min)
        set(option_max)
        set(option_valeurs)
        if(option_type STREQUAL "booleen")
          _lepton_json(defaut BOOLEAN "${json}" ${fichier} options ${i} defaut)
        elseif(option_type STREQUAL "entier")
          _lepton_json(defaut NUMBER "${json}" ${fichier} options ${i} defaut)
          _lepton_json(option_min NUMBER "${json}" ${fichier} options ${i} min)
          _lepton_json(option_max NUMBER "${json}" ${fichier} options ${i} max)
        elseif(option_type MATCHES "^(enumeration|chaine)$")
          _lepton_json(defaut STRING "${json}" ${fichier} options ${i} defaut)
          if(option_type STREQUAL "enumeration")
            _lepton_json(option_valeurs ARRAY "${json}" ${fichier} options ${i} valeurs)
          endif()
        else()
          _lepton_manifeste_erreur(${fichier} "options[${i}] : type « ${option_type} » inconnu")
        endif()
        if(defaut_ABSENT)
          _lepton_manifeste_erreur(${fichier} "options[${i}] : champ obligatoire « defaut » absent")
        endif()
        if(NOT option_portee MATCHES "^(privee|publique)$")
          _lepton_manifeste_erreur(${fichier} "options[${i}] : portée « ${option_portee} » inconnue")
        endif()
        _lepton_option_controle(${fichier} "options[${i}] (${option_nom}) : défaut" ${option_type}
          "${defaut}" "${option_min}" "${option_max}" "${option_valeurs}")
        set(valeur "${defaut}")
        set(variable ${LEPTON_OPTION_PREFIXE}${nom}_${option_nom})
        if(DEFINED ${variable})
          set(valeur "${${variable}}")
          _lepton_option_controle(${fichier} "${variable} (valeur fixée : graine ou -D)" ${option_type}
            "${valeur}" "${option_min}" "${option_max}" "${option_valeurs}")
        endif()
        set_property(GLOBAL APPEND PROPERTY LEPTON_OPTION_VARIABLES ${variable})
        if(option_type STREQUAL "booleen")
          if(valeur)
            set(valeur 1)
          else()
            set(valeur 0)
          endif()
        elseif(option_type STREQUAL "chaine")
          string(REPLACE "\\" "\\\\" valeur "${valeur}")
          string(REPLACE "\"" "\\\"" valeur "${valeur}")
          set(valeur "\"${valeur}\"")
        endif()
        list(APPEND ${option_portee}_definitions "${option_nom}=${valeur}")
      endforeach()
    endif()
  endif()

  set(p LEPTON_GREFFON_${nom})
  set(${p}_FICHIER ${fichier} PARENT_SCOPE)
  set(${p}_TYPE ${type} PARENT_SCOPE)
  set(${p}_VERSION ${version} PARENT_SCOPE)
  set(${p}_DESTINATION "${destination}" PARENT_SCOPE)
  set(${p}_BIBLIOTHEQUE "${bibliotheque}" PARENT_SCOPE)
  set(${p}_SOURCES "${sources}" PARENT_SCOPE)
  set(${p}_DEPENDANCES "${dependances}" PARENT_SCOPE)
  foreach(portee privee publique)
    string(TOUPPER ${portee} P)
    set(${p}_${P}_DEFINITIONS "${${portee}_definitions}" PARENT_SCOPE)
    set(${p}_${P}_DRAPEAUX "${${portee}_drapeaux}" PARENT_SCOPE)
    set(${p}_${P}_INCLUSIONS "${${portee}_inclusions}" PARENT_SCOPE)
  endforeach()
  foreach(champ coeurs vecteurs remplacants_forts demarrage openocd openocd_cible sonde famille coeur abi_flottante
          entete_config_noyau script_liens frequence_cpu qemu_machine tests)
    string(TOUPPER ${champ} C)
    set(${p}_${C} "${${champ}}" PARENT_SCOPE)
  endforeach()
  set(LEPTON_GREFFONS ${LEPTON_GREFFONS} ${nom} PARENT_SCOPE)
endfunction()

# _lepton_greffon_publiques(<nom>) : options publiques du greffon sur lepton_options.
function(_lepton_greffon_publiques nom)
  set(p LEPTON_GREFFON_${nom})
  target_compile_definitions(lepton_options INTERFACE ${${p}_PUBLIQUE_DEFINITIONS})
  target_compile_options(lepton_options INTERFACE ${${p}_PUBLIQUE_DRAPEAUX})
  set(inclusions ${${p}_PUBLIQUE_INCLUSIONS})
  list(TRANSFORM inclusions PREPEND ${LEPTON_SRC}/)
  target_include_directories(lepton_options INTERFACE ${inclusions})
endfunction()

# _lepton_greffon_privees(<nom> <fichiers relatifs à sys/root/src>...) : options privées du
# greffon sur des fichiers liés comme objets (démarrage, vecteurs, remplaçants forts).
function(_lepton_greffon_privees nom)
  set(p LEPTON_GREFFON_${nom})
  set(fichiers ${ARGN})
  if(NOT fichiers)
    return()
  endif()
  list(TRANSFORM fichiers PREPEND ${LEPTON_SRC}/)
  if(${p}_PRIVEE_DEFINITIONS)
    set_property(SOURCE ${fichiers} APPEND PROPERTY COMPILE_DEFINITIONS ${${p}_PRIVEE_DEFINITIONS})
  endif()
  if(${p}_PRIVEE_DRAPEAUX)
    set_property(SOURCE ${fichiers} APPEND PROPERTY COMPILE_OPTIONS ${${p}_PRIVEE_DRAPEAUX})
  endif()
  if(${p}_PRIVEE_INCLUSIONS)
    set(inclusions ${${p}_PRIVEE_INCLUSIONS})
    list(TRANSFORM inclusions PREPEND ${LEPTON_SRC}/)
    set_property(SOURCE ${fichiers} APPEND PROPERTY INCLUDE_DIRECTORIES ${inclusions})
  endif()
endfunction()

# _lepton_greffon_fichier(<sortie> <nom> <fichier relatif à la destination>) : chemin relatif à
# sys/root/src ; fichier absent : erreur.
function(_lepton_greffon_fichier sortie nom fichier)
  set(p LEPTON_GREFFON_${nom})
  set(chemin ${${p}_DESTINATION}/${fichier})
  if(NOT EXISTS ${LEPTON_SRC}/${chemin})
    _lepton_manifeste_erreur(${${p}_FICHIER} "fichier absent : ${LEPTON_SRC}/${chemin}")
  endif()
  set(${sortie} ${chemin} PARENT_SCOPE)
endfunction()

# _lepton_sonde_cfg(<sortie> <nom> <cfg du BSP>) : sonde choisie par son numéro de série (ENV-45,
# PA-77 ; EP-6, PA-E12), pour tout BSP à champ openocd. Numéro, par ordre de priorité :
# 1. LEPTON_BOARD_PROBE_SERIAL (-D ; noyau utilisé sans lepton, bancs) ; LEPTON_BOARD_STLINK_SERIAL
#    (ancien nom, BSP nucleo-wl55jc1) : alias transitoire ;
# 2. première carte du BSP <nom> pour la sonde LEPTON_BOARD_SONDE dans le fichier de sondes du poste
#    LEPTON_POSTE_SONDES (défaut <trunk>/../.lepton/sondes.cmake, non versionné, écrit par l'outil de
#    l'espace : set(LEPTON_POSTE_SONDES_<bsp> "<sonde>|<numéro>|<carte>;…"), ordre des cartes) ; le
#    fichier change : nouvelle configuration (fichier inclus, suivi par CMake) ;
# 3. aucun : <sortie> = cfg du BSP (première sonde trouvée).
# Numéro trouvé : <sortie> = ${CMAKE_BINARY_DIR}/openocd-<nom>.cfg, générée, qui annonce le numéro et
# sa provenance, source la cfg du BSP et y ajoute « adapter serial » (ST-LINK et CMSIS-DAP, OpenOCD
# 0.12.0). Pose LEPTON_BOARD_PROBE_SERIALS dans la portée de l'appelant : numéro retenu en tête, puis
# ceux des autres cartes du BSP pour cette sonde (tests à deux cartes : carte paire).
function(_lepton_sonde_cfg sortie nom cfg_bsp)
  set(LEPTON_BOARD_PROBE_SERIAL "" CACHE STRING
      "Numéro de série de la sonde de la carte (adapter serial d'OpenOCD ; vide : fichier de sondes du poste, sinon première sonde trouvée)")
  set(LEPTON_POSTE_SONDES "${CMAKE_SOURCE_DIR}/../.lepton/sondes.cmake" CACHE FILEPATH
      "Fichier de sondes du poste (cartes par BSP, écrit par lepton generate ; absent : aucune carte)")
  set(series)
  set(cartes)
  if(EXISTS "${LEPTON_POSTE_SONDES}")
    include("${LEPTON_POSTE_SONDES}")   # fichier inclus : dépendance de configuration posée par CMake
    foreach(entree IN LISTS LEPTON_POSTE_SONDES_${nom})
      string(REPLACE "|" ";" champs "${entree}")
      list(LENGTH champs n)
      if(NOT n EQUAL 3)
        message(FATAL_ERROR "${LEPTON_POSTE_SONDES} : entrée « ${entree} » de LEPTON_POSTE_SONDES_${nom}, "
                            "« <sonde>|<numéro>|<carte> » attendu (lepton generate le régénère)")
      endif()
      list(GET champs 0 s)
      if(s STREQUAL "${LEPTON_BOARD_SONDE}")
        list(GET champs 1 numero)
        list(GET champs 2 carte)
        list(APPEND series ${numero})
        list(APPEND cartes ${carte})
      endif()
    endforeach()
  endif()
  set(serie "${LEPTON_BOARD_PROBE_SERIAL}")
  set(origine "LEPTON_BOARD_PROBE_SERIAL")
  if(serie STREQUAL "" AND NOT "${LEPTON_BOARD_STLINK_SERIAL}" STREQUAL "")
    message(DEPRECATION "LEPTON_BOARD_STLINK_SERIAL est remplacée par LEPTON_BOARD_PROBE_SERIAL "
                        "(ENV-45) : valeur ${LEPTON_BOARD_STLINK_SERIAL} reprise")
    set(serie "${LEPTON_BOARD_STLINK_SERIAL}")
  endif()
  if(serie STREQUAL "" AND series)
    list(GET series 0 serie)
    list(GET cartes 0 carte)
    set(origine "carte ${carte}, fichier de sondes du poste")
    message(STATUS "Lepton : sonde de la carte ${carte} : ${serie} (${LEPTON_POSTE_SONDES})")
  endif()
  if(serie STREQUAL "")
    set(LEPTON_BOARD_PROBE_SERIALS "${series}" PARENT_SCOPE)
    set(${sortie} ${cfg_bsp} PARENT_SCOPE)
    return()
  endif()
  if(NOT serie MATCHES "^[A-Za-z0-9._:-]+$")
    message(FATAL_ERROR "LEPTON_BOARD_PROBE_SERIAL « ${serie} » : numéro de série attendu "
                        "(lettres, chiffres, . _ : -), tel qu'OpenOCD l'affiche")
  endif()
  list(REMOVE_ITEM series ${serie})
  list(PREPEND series ${serie})
  set(LEPTON_BOARD_PROBE_SERIALS "${series}" PARENT_SCOPE)
  set(cfg ${CMAKE_BINARY_DIR}/openocd-${nom}.cfg)
  file(CONFIGURE OUTPUT ${cfg} @ONLY CONTENT
"# généré par cmake/lepton_greffons.cmake du noyau (numéro de série de la sonde, ${origine}) : ne pas éditer
echo \"Lepton : sonde demandée ${serie} (${origine})\"
source {${cfg_bsp}}
adapter serial ${serie}
")
  set(${sortie} ${cfg} PARENT_SCOPE)
endfunction()

# _lepton_sonde_composee(<sortie> <nom>) : EP-5 (PA-E10 du chantier espace-projet). Sonde choisie par
# LEPTON_BOARD_PROBE (vide : première sonde du champ sonde, la sonde intégrée), hors de la liste :
# erreur. BSP à champ openocd_cible : <sortie> = ${CMAKE_BINARY_DIR}/openocd-<nom>-<sonde>.cfg,
# générée, qui source l'interface du noyau (debug/openocd/sonde-<sonde>.cfg) puis la cible ; sans
# openocd_cible : <sortie> vide (cfg du champ openocd, sonde intégrée seule). Pose
# LEPTON_BOARD_SONDE (sonde retenue) dans la portée de l'appelant.
function(_lepton_sonde_composee sortie nom)
  set(b LEPTON_GREFFON_${nom})
  set(LEPTON_BOARD_PROBE "" CACHE STRING
      "Sonde de la carte parmi celles du BSP (champ sonde : stlink, cmsis-dap, jlink ; vide : la première)")
  set(sondes ${${b}_SONDE})
  list(GET sondes 0 sonde)
  if(NOT "${LEPTON_BOARD_PROBE}" STREQUAL "")
    if(NOT LEPTON_BOARD_PROBE IN_LIST sondes)
      message(FATAL_ERROR "LEPTON_BOARD_PROBE « ${LEPTON_BOARD_PROBE} » : sonde non admise par le BSP "
                          "${nom} (${sondes})")
    endif()
    set(sonde ${LEPTON_BOARD_PROBE})
  endif()
  set(LEPTON_BOARD_SONDE ${sonde} PARENT_SCOPE)
  set(${sortie} "" PARENT_SCOPE)
  if(NOT ${b}_OPENOCD_CIBLE)
    return()
  endif()
  set(interface ${CMAKE_SOURCE_DIR}/debug/openocd/sonde-${sonde}.cfg)
  if(NOT EXISTS ${interface})
    message(FATAL_ERROR "interface de sonde absente : ${interface} (sonde ${sonde} du BSP ${nom})")
  endif()
  set(sources "source {${interface}}\n")
  foreach(fichier IN LISTS ${b}_OPENOCD_CIBLE)
    _lepton_greffon_fichier(cible ${nom} ${fichier})
    string(APPEND sources "source {${LEPTON_SRC}/${cible}}\n")
  endforeach()
  set(cfg ${CMAKE_BINARY_DIR}/openocd-${nom}-${sonde}.cfg)
  file(CONFIGURE OUTPUT ${cfg} @ONLY CONTENT
"# généré par cmake/lepton_greffons.cmake du noyau (sonde ${sonde}, LEPTON_BOARD_PROBE ; EP-5) : ne pas éditer
${sources}")
  set(${sortie} ${cfg} PARENT_SCOPE)
endfunction()

# lepton_greffons_carte(<nom>) : carte décrite par le manifeste BSP <nom> et sa famille. Pose
# LEPTON_BOARD_FAMILLE, LEPTON_BOARD_MEMORY_LD, LEPTON_BOARD_CPU_FREQ,
# LEPTON_BOARD_KERNEL_CONFIG_HEADER (relatif au trunk, pour mklepton), LEPTON_QEMU_MACHINE,
# LEPTON_BOARD_OPENOCD_CFG (cfg OpenOCD de la cible flash et des tests : champ openocd, un seul
# fichier, ou cfg générée si un numéro de série est trouvé : LEPTON_BOARD_PROBE_SERIAL, sinon fichier de
# sondes du poste, EP-6), LEPTON_BOARD_PROBE_SERIALS (numéro retenu, puis ceux des autres cartes du BSP),
# LEPTON_BOARD_OPENOCD_CFG_BSP
# (sans numéro de sonde : champ openocd, ou, BSP à openocd_cible, cfg composée de l'interface de la
# sonde LEPTON_BOARD_PROBE et de la cible, EP-5 ; base d'une cfg propre au BSP, ex. carte paire),
# LEPTON_BOARD_SONDE (sonde retenue),
# LEPTON_BOARD_DEMARRAGE_SOURCES (OBJECT bsp_demarrage), LEPTON_BOARD_OBJECT_SOURCES (vecteurs et
# remplaçants forts de la famille, OBJECT bsp_objets) et LEPTON_BOARD_CMAKE (CMakeLists.txt
# facultatif du BSP : paramètres hors manifeste, PA-7 Q3, à inclure par l'appelant).
function(lepton_greffons_carte nom)
  set(b LEPTON_GREFFON_${nom})
  if(NOT ${b}_TYPE STREQUAL "bsp")
    _lepton_manifeste_erreur(${${b}_FICHIER} "LEPTON_BOARD=${nom} : type bsp attendu, ${${b}_TYPE} trouvé")
  endif()
  set(famille ${${b}_FAMILLE})
  set(f LEPTON_GREFFON_${famille})
  if(NOT famille IN_LIST LEPTON_GREFFONS OR NOT ${f}_TYPE STREQUAL "famille")
    _lepton_manifeste_erreur(${${b}_FICHIER} "famille « ${famille} » : aucun greffon famille de ce nom")
  endif()
  if(NOT ${b}_COEUR STREQUAL LEPTON_CPU)
    _lepton_manifeste_erreur(${${b}_FICHIER} "cœur ${${b}_COEUR}, LEPTON_CPU=${LEPTON_CPU}")
  endif()
  if(NOT ${b}_COEUR IN_LIST ${f}_COEURS)
    _lepton_manifeste_erreur(${${b}_FICHIER}
      "cœur ${${b}_COEUR} non couvert par la famille ${famille} (${${f}_COEURS})")
  endif()
  if(${b}_ABI_FLOTTANTE AND NOT ${b}_ABI_FLOTTANTE STREQUAL LEPTON_FLOAT_ABI)
    _lepton_manifeste_erreur(${${b}_FICHIER}
      "ABI flottante ${${b}_ABI_FLOTTANTE} imposée, LEPTON_FLOAT_ABI=${LEPTON_FLOAT_ABI}")
  endif()

  _lepton_greffon_fichier(ld ${nom} "${${b}_SCRIPT_LIENS}")
  set(LEPTON_BOARD_MEMORY_LD ${LEPTON_SRC}/${ld} PARENT_SCOPE)
  set(LEPTON_BOARD_CPU_FREQ ${${b}_FREQUENCE_CPU} PARENT_SCOPE)
  if(${b}_ENTETE_CONFIG_NOYAU)
    _lepton_greffon_fichier(entete ${nom} ${${b}_ENTETE_CONFIG_NOYAU})
    file(RELATIVE_PATH entete ${CMAKE_SOURCE_DIR} ${LEPTON_SRC}/${entete})
    set(LEPTON_BOARD_KERNEL_CONFIG_HEADER ${entete} PARENT_SCOPE)
  endif()
  set(LEPTON_QEMU_MACHINE "${${b}_QEMU_MACHINE}" PARENT_SCOPE)
  list(LENGTH ${b}_OPENOCD n)
  if(n GREATER 1)
    _lepton_manifeste_erreur(${${b}_FICHIER} "champ « openocd » : un seul fichier pris en charge (${n})")
  endif()
  set(LEPTON_BOARD_OPENOCD_CFG PARENT_SCOPE)
  set(LEPTON_BOARD_OPENOCD_CFG_BSP PARENT_SCOPE)
  set(LEPTON_BOARD_SONDE PARENT_SCOPE)
  set(LEPTON_BOARD_PROBE_SERIALS PARENT_SCOPE)
  if(n EQUAL 1)
    _lepton_greffon_fichier(cfg ${nom} ${${b}_OPENOCD})
    set(cfg_bsp ${LEPTON_SRC}/${cfg})
    _lepton_sonde_composee(composee ${nom})
    if(composee)
      set(cfg_bsp ${composee})
    endif()
    set(LEPTON_BOARD_SONDE ${LEPTON_BOARD_SONDE} PARENT_SCOPE)
    set(LEPTON_BOARD_OPENOCD_CFG_BSP ${cfg_bsp} PARENT_SCOPE)
    _lepton_sonde_cfg(cfg ${nom} ${cfg_bsp})
    set(LEPTON_BOARD_OPENOCD_CFG ${cfg} PARENT_SCOPE)
    set(LEPTON_BOARD_PROBE_SERIALS "${LEPTON_BOARD_PROBE_SERIALS}" PARENT_SCOPE)
  endif()
  set(demarrage)
  foreach(fichier IN LISTS ${b}_DEMARRAGE)
    _lepton_greffon_fichier(chemin ${nom} ${fichier})
    list(APPEND demarrage ${chemin})
  endforeach()
  set(LEPTON_BOARD_DEMARRAGE_SOURCES ${demarrage} PARENT_SCOPE)
  _lepton_greffon_privees(${nom} ${demarrage})
  set(objets)
  foreach(fichier IN LISTS ${f}_VECTEURS ${f}_REMPLACANTS_FORTS)
    _lepton_greffon_fichier(chemin ${famille} ${fichier})
    list(APPEND objets ${chemin})
  endforeach()
  set(LEPTON_BOARD_OBJECT_SOURCES ${objets} PARENT_SCOPE)
  _lepton_greffon_privees(${famille} ${objets})
  set(LEPTON_BOARD_CMAKE PARENT_SCOPE)
  if(EXISTS ${LEPTON_SRC}/${${b}_DESTINATION}/CMakeLists.txt)
    set(LEPTON_BOARD_CMAKE ${LEPTON_SRC}/${${b}_DESTINATION}/CMakeLists.txt PARENT_SCOPE)
  endif()
  set(LEPTON_BOARD_FAMILLE ${famille} PARENT_SCOPE)

  _lepton_greffon_publiques(${famille})
  _lepton_greffon_publiques(${nom})
  message(STATUS "carte ${nom} : famille ${famille}, cœur ${${b}_COEUR}")
endfunction()

# lepton_greffons_appliquer() : sources et options des greffons (presets croisés) ; pose
# LEPTON_GREFFONS_BIBLIOTHEQUES (bibliothèques créées, à ajouter au groupe d'édition de liens).
function(lepton_greffons_appliquer)
  set(creees)
  foreach(nom IN LISTS LEPTON_GREFFONS)
    set(p LEPTON_GREFFON_${nom})
    if(NOT ${p}_TYPE STREQUAL "noyau")
      continue()
    endif()
    _lepton_greffon_publiques(${nom})
    set(fichiers)
    foreach(cible kernel lib sbin bin kernel_demarrage)
      if(TARGET ${cible})
        get_target_property(s ${cible} SOURCES)
        list(APPEND fichiers ${s})
      endif()
    endforeach()
    if(${p}_PRIVEE_DEFINITIONS)
      set_property(SOURCE ${fichiers} APPEND PROPERTY COMPILE_DEFINITIONS ${${p}_PRIVEE_DEFINITIONS})
    endif()
    if(${p}_PRIVEE_DRAPEAUX)
      set_property(SOURCE ${fichiers} APPEND PROPERTY COMPILE_OPTIONS ${${p}_PRIVEE_DRAPEAUX})
    endif()
    if(${p}_PRIVEE_INCLUSIONS)
      set(inclusions ${${p}_PRIVEE_INCLUSIONS})
      list(TRANSFORM inclusions PREPEND ${LEPTON_SRC}/)
      set_property(SOURCE ${fichiers} APPEND PROPERTY INCLUDE_DIRECTORIES ${inclusions})
    endif()
  endforeach()

  # fichiers liés comme objets (bsp_demarrage, bsp_objets) : hors découverte des sources
  set(objets ${LEPTON_BOARD_DEMARRAGE_SOURCES} ${LEPTON_BOARD_OBJECT_SOURCES})
  list(TRANSFORM objets PREPEND ${LEPTON_SRC}/)

  foreach(nom IN LISTS LEPTON_GREFFONS)
    set(p LEPTON_GREFFON_${nom})
    _lepton_greffon_actif(actif ${nom})
    if(NOT actif)
      continue()
    endif()

    set(fichiers)
    foreach(s IN LISTS ${p}_SOURCES)
      set(rep ${LEPTON_SRC}/${${p}_DESTINATION})
      if(NOT s STREQUAL ".")
        string(APPEND rep /${s})
      endif()
      if(s MATCHES "\\.(c|S)$" AND EXISTS ${rep} AND NOT IS_DIRECTORY ${rep})
        list(APPEND fichiers ${rep})   # fichier désigné (PA-7 Q2)
        continue()
      endif()
      if(NOT IS_DIRECTORY ${rep})
        _lepton_manifeste_erreur(${${p}_FICHIER} "répertoire ou fichier de sources absent : ${rep}")
      endif()
      file(GLOB cpp CONFIGURE_DEPENDS ${rep}/*.cpp)
      if(cpp)
        _lepton_manifeste_erreur(${${p}_FICHIER} "sources C++ non prises en charge : ${cpp}")
      endif()
      file(GLOB trouves CONFIGURE_DEPENDS ${rep}/*.c ${rep}/*.S)
      list(SORT trouves)
      list(APPEND fichiers ${trouves})
    endforeach()
    if(objets)
      list(REMOVE_ITEM fichiers ${objets})
    endif()
    if(NOT fichiers)
      message(STATUS "greffon ${nom} : aucune source")
      continue()
    endif()

    set(bib ${${p}_BIBLIOTHEQUE})
    if(NOT TARGET ${bib})
      add_library(${bib} STATIC)
      target_link_libraries(${bib} PRIVATE lepton_options)
      add_dependencies(${bib} board_mkconf)
      list(APPEND creees ${bib})
    endif()
    target_sources(${bib} PRIVATE ${fichiers})

    # portée : privée et publique du greffon, publique de ses dépendances (hors noyau, famille et
    # BSP, déjà dans lepton_options)
    set(definitions ${${p}_PRIVEE_DEFINITIONS})
    set(drapeaux ${${p}_PRIVEE_DRAPEAUX})
    set(inclusions ${${p}_PRIVEE_INCLUSIONS})
    set(globales noyau famille bsp)
    set(deps ${${p}_DEPENDANCES})
    if(NOT ${p}_TYPE IN_LIST globales)
      list(PREPEND deps ${nom})
    endif()
    foreach(dep IN LISTS deps)
      if(NOT dep IN_LIST LEPTON_GREFFONS)
        _lepton_manifeste_erreur(${${p}_FICHIER} "dépendance « ${dep} » : aucun greffon de ce nom")
      endif()
      if(NOT LEPTON_GREFFON_${dep}_TYPE IN_LIST globales)
        list(APPEND definitions ${LEPTON_GREFFON_${dep}_PUBLIQUE_DEFINITIONS})
        list(APPEND drapeaux ${LEPTON_GREFFON_${dep}_PUBLIQUE_DRAPEAUX})
        list(APPEND inclusions ${LEPTON_GREFFON_${dep}_PUBLIQUE_INCLUSIONS})
      endif()
    endforeach()
    list(TRANSFORM inclusions PREPEND ${LEPTON_SRC}/)
    if(definitions)
      set_property(SOURCE ${fichiers} APPEND PROPERTY COMPILE_DEFINITIONS ${definitions})
    endif()
    if(drapeaux)
      set_property(SOURCE ${fichiers} APPEND PROPERTY COMPILE_OPTIONS ${drapeaux})
    endif()
    if(inclusions)
      set_property(SOURCE ${fichiers} APPEND PROPERTY INCLUDE_DIRECTORIES ${inclusions})
    endif()
    message(STATUS "greffon ${nom} : ${bib} (${${p}_SOURCES})")
  endforeach()
  set(LEPTON_GREFFONS_BIBLIOTHEQUES ${creees} PARENT_SCOPE)
endfunction()

# _lepton_greffon_actif(<sortie> <nom>) : greffon compilé dans cette configuration (hors noyau) :
# famille et BSP de la carte seuls, tout greffon d'un autre type.
function(_lepton_greffon_actif sortie nom)
  set(p LEPTON_GREFFON_${nom})
  if(${p}_TYPE STREQUAL "noyau"
     OR (${p}_TYPE STREQUAL "famille" AND NOT nom STREQUAL LEPTON_BOARD_FAMILLE)
     OR (${p}_TYPE STREQUAL "bsp" AND NOT nom STREQUAL LEPTON_BOARD))
    set(${sortie} FALSE PARENT_SCOPE)
  else()
    set(${sortie} TRUE PARENT_SCOPE)
  endif()
endfunction()

# lepton_greffons_tests() : répertoire `tests` de chaque greffon actif, par add_subdirectory
# (construction : ${CMAKE_BINARY_DIR}/greffons/<nom>/tests). Variables offertes à ce répertoire :
# LEPTON_GREFFON_TEST_NOM (nom du greffon), LEPTON_TESTS_NOYAU (tests/ du greffon noyau dans le
# trunk : smoke_lsh.py, kal_openocd.py), et celles de la carte (LEPTON_QEMU_MACHINE, LEPTON_QEMU_ARM,
# LEPTON_BOARD_SERIAL_PORT, LEPTON_OPENOCD, LEPTON_BOARD_OPENOCD_CFG, LEPTON_BOARD_OPENOCD_CFG_BSP,
# LEPTON_BOARD_PROBE_SERIALS, LEPTON_BOARD_UNAME_MACHINE).
function(lepton_greffons_tests)
  set(LEPTON_TESTS_NOYAU ${CMAKE_SOURCE_DIR}/tests)
  foreach(nom IN LISTS LEPTON_GREFFONS)
    set(p LEPTON_GREFFON_${nom})
    _lepton_greffon_actif(actif ${nom})
    if(NOT actif OR "${${p}_TESTS}" STREQUAL "")
      continue()
    endif()
    set(rep ${LEPTON_SRC}/${${p}_DESTINATION}/${${p}_TESTS})
    if(NOT EXISTS ${rep}/CMakeLists.txt)
      _lepton_manifeste_erreur(${${p}_FICHIER} "champ « tests » : ${rep}/CMakeLists.txt absent")
    endif()
    set(LEPTON_GREFFON_TEST_NOM ${nom})
    add_subdirectory(${rep} ${CMAKE_BINARY_DIR}/greffons/${nom}/tests)
    message(STATUS "greffon ${nom} : tests ${${p}_TESTS}")
  endforeach()
endfunction()

# lepton_greffon_test(NAME <nom> COMMAND <commande>... [LABELS <étiquette>...]
#                     [PROPERTIES <propriété> <valeur>...]) : dans le répertoire `tests` d'un
# greffon, test « <greffon>.<nom> », étiquettes greffon:<greffon>, arch:<cœur>, backend:<b> ajoutées,
# exécuté dans son répertoire de construction.
function(lepton_greffon_test)
  cmake_parse_arguments(PARSE_ARGV 0 t "" "NAME" "COMMAND;LABELS;PROPERTIES")
  if(NOT LEPTON_GREFFON_TEST_NOM OR NOT t_NAME OR NOT t_COMMAND OR t_UNPARSED_ARGUMENTS)
    message(FATAL_ERROR "lepton_greffon_test(NAME … COMMAND … [LABELS …] [PROPERTIES …]) : "
      "dans le répertoire « tests » d'un greffon ; reçu : NAME « ${t_NAME} », "
      "en trop « ${t_UNPARSED_ARGUMENTS} »")
  endif()
  set(test ${LEPTON_GREFFON_TEST_NOM}.${t_NAME})
  add_test(NAME ${test} COMMAND ${t_COMMAND} WORKING_DIRECTORY ${CMAKE_CURRENT_BINARY_DIR})
  set(etiquettes greffon:${LEPTON_GREFFON_TEST_NOM} ${t_LABELS} arch:${LEPTON_CPU}
      backend:${LEPTON_KAL_BACKEND})
  set_tests_properties(${test} PROPERTIES LABELS "${etiquettes}" ${t_PROPERTIES})
endfunction()

# --- lecture -------------------------------------------------------------------------------------
set(LEPTON_GREFFONS)
file(GLOB_RECURSE lepton_manifestes CONFIGURE_DEPENDS ${LEPTON_SRC}/${LEPTON_MANIFESTE_GREFFON})
list(SORT lepton_manifestes)
foreach(f IN LISTS lepton_manifestes)
  _lepton_greffon_lire(${f})
endforeach()
get_property(lepton_options_lues GLOBAL PROPERTY LEPTON_OPTION_VARIABLES)
get_cmake_property(lepton_variables CACHE_VARIABLES)
foreach(v IN LISTS lepton_variables)
  if(v MATCHES "^${LEPTON_OPTION_PREFIXE}" AND NOT v IN_LIST lepton_options_lues)
    message(WARNING "${v} : aucune option correspondante dans les manifestes des greffons "
                    "(LEPTON_OPTION_<greffon>_<NOM>) ; valeur ignorée")
  endif()
endforeach()
message(STATUS "greffons : ${LEPTON_GREFFONS}")
