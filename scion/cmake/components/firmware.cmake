# Firmware d'une carte (presets croisés) : configuration générée par mklepton, pseudo-binaires
# (bibliothèques sbin, bin) déclarés par le mkconf de la carte, exécutable lepton.elf et sorties
# lepton.bin, lepton.hex, lepton.map, lepton.occupation.txt (BLD-1, BLD-4).
#
# Exécutif (BLD-1, décisions 2 et 4) : main et matériel du micro-noyau (sources), sources générées
# par mklepton (OBJECT generated : table des périphériques, liée en premier, hors du cycle
# kernel ↔ bsp), démarrage générique (OBJECT kernel_demarrage), démarrage de la carte (OBJECT
# bsp_demarrage, champ demarrage du BSP), vecteurs et remplaçants forts de la famille (OBJECT
# bsp_objets) ; puis le groupe sbin, bin, kernel, lib, bsp. kernel_demarrage et bsp_demarrage sont
# liés à tout exécutable de la carte (lepton, banc KAL) ; bsp_objets à lepton seul.

if(NOT LEPTON_BOARD_MKCONF)
  message(STATUS "firmware : aucun mkconf pour la carte ${LEPTON_BOARD} (firmware non construit)")
  return()
endif()

# --- configuration générée (kernel_mkconf.h, dev_mkconf.c, bin_mkconf.c, dev_dskimg.c) ----------
foreach(v LEPTON_BOARD_CPU_FREQ LEPTON_BOARD_KERNEL_CONFIG_HEADER)
  if(NOT ${v})
    message(FATAL_ERROR "firmware : ${v} non défini pour la carte ${LEPTON_BOARD}")
  endif()
endforeach()
lepton_generate(board XML ${LEPTON_BOARD_MKCONF}
                CPU_FREQ ${LEPTON_BOARD_CPU_FREQ}
                KERNEL_CONFIG_HEADER ${LEPTON_BOARD_KERNEL_CONFIG_HEADER})
# kernel_mkconf.h (chemin d'inclusion, kernelconf.h) et en-tête projet relatif au trunk
target_include_directories(lepton_options INTERFACE ${board_GENERATED_DIR} ${CMAKE_SOURCE_DIR})
foreach(lib IN LISTS LEPTON_KERNEL_GROUP)
  add_dependencies(${lib} board_mkconf)
endforeach()

# lepton_add_objects(<nom> SOURCES <fichiers relatifs à sys/root/src>) : bibliothèque OBJECT liée
# directement aux exécutables (objets toujours retenus, contrairement aux membres d'une archive).
function(lepton_add_objects name)
  cmake_parse_arguments(ARG "" "" "SOURCES" ${ARGN})
  list(TRANSFORM ARG_SOURCES PREPEND ${LEPTON_SRC}/)
  add_library(${name} OBJECT ${ARG_SOURCES})
  target_link_libraries(${name} PRIVATE lepton_options)
  add_dependencies(${name} board_mkconf)
endfunction()

add_library(generated OBJECT
  ${board_GENERATED_DIR}/dev_mkconf.c
  ${board_GENERATED_DIR}/bin_mkconf.c
  ${board_GENERATED_DIR}/dev_dskimg.c)
target_link_libraries(generated PRIVATE lepton_options)
add_dependencies(generated board_mkconf)
lepton_add_objects(kernel_demarrage SOURCES ${LEPTON_ISA_STARTUP_SOURCES})
set(firmware_objects generated kernel_demarrage)
if(LEPTON_BOARD_DEMARRAGE_SOURCES)
  lepton_add_objects(bsp_demarrage SOURCES ${LEPTON_BOARD_DEMARRAGE_SOURCES})
  list(APPEND firmware_objects bsp_demarrage)
endif()
if(LEPTON_BOARD_OBJECT_SOURCES)
  lepton_add_objects(bsp_objets SOURCES ${LEPTON_BOARD_OBJECT_SOURCES})
  list(APPEND firmware_objects bsp_objets)
endif()

# --- pseudo-binaires : <binaries src_path="…"><bin name="…"> du mkconf → src/<src_path>/<nom>.c,
# ou tous les .c de src/<src_path>/<nom>/ (binaire en plusieurs fichiers, ex. bin/net/ftpd) -------
file(STRINGS ${CMAKE_SOURCE_DIR}/${LEPTON_BOARD_MKCONF} mkconf_lines)
set(sbin_sources)
set(bin_sources)
set(src_path)
foreach(l IN LISTS mkconf_lines)
  if(l MATCHES "<binaries[^>]*src_path=\"([^\"]+)\"")
    set(src_path ${CMAKE_MATCH_1})
  elseif(l MATCHES "^[ \t]*<bin name=\"([^\"]+)\"" AND src_path)
    set(bin_name ${CMAKE_MATCH_1})
    if(IS_DIRECTORY ${LEPTON_SRC}/${src_path}/${bin_name})
      file(GLOB bin_files RELATIVE ${LEPTON_SRC} ${LEPTON_SRC}/${src_path}/${bin_name}/*.c)
      list(SORT bin_files)
    else()
      set(bin_files ${src_path}/${bin_name}.c)
    endif()
    if(src_path MATCHES "^sbin")
      list(APPEND sbin_sources ${bin_files})
    else()
      list(APPEND bin_sources ${bin_files})
    endif()
  endif()
endforeach()
set(firmware_libs)
if(sbin_sources)
  lepton_add_library(sbin SOURCES ${sbin_sources})
  add_dependencies(sbin board_mkconf)
  list(APPEND firmware_libs sbin)
endif()
if(bin_sources)
  lepton_add_library(bin SOURCES ${bin_sources})
  add_dependencies(bin board_mkconf)
  list(APPEND firmware_libs bin)
endif()

# --- greffons : manifestes lepton-greffon.json (BLD-2) ---------------------------------------------
enable_language(ASM)   # fichiers .S des greffons (décision 7)
lepton_greffons_appliquer()
list(APPEND firmware_libs ${LEPTON_GREFFONS_BIBLIOTHEQUES})

# --- exécutables -----------------------------------------------------------------------------------
list(JOIN firmware_libs "," LEPTON_FIRMWARE_GROUP_CSV)
if(LEPTON_FIRMWARE_GROUP_CSV)
  string(APPEND LEPTON_FIRMWARE_GROUP_CSV ",")
endif()

# lepton_link_firmware(<cible>) : édition de liens d'un exécutable de la carte (configuration
# générée et démarrage en objets, pseudo-binaires, noyau complet, micro-noyau, scripts de liens) ;
# utilisé par lepton et par le banc KAL (tests/kal).
function(lepton_link_firmware target)
  set_target_properties(${target} PROPERTIES SUFFIX .elf)
  add_dependencies(${target} board_mkconf)
  set(objets generated kernel_demarrage)
  if(TARGET bsp_demarrage)
    list(APPEND objets bsp_demarrage)
  endif()
  target_link_libraries(${target} PRIVATE lepton_options ${objets}
    "$<LINK_GROUP:RESCAN,${LEPTON_FIRMWARE_GROUP_CSV}${LEPTON_KERNEL_GROUP_CSV}>"
    ${LEPTON_KAL_LINK_LIBS} ${LEPTON_SYSTEM_LIBS})
  target_link_options(${target} PRIVATE
    -T${LEPTON_BOARD_MEMORY_LD} -T${CMAKE_SOURCE_DIR}/ld/common-cortexm.ld
    -Wl,-Map=${CMAKE_BINARY_DIR}/${target}.map -Wl,--print-memory-usage)
  set_property(TARGET ${target} APPEND PROPERTY LINK_DEPENDS
    ${LEPTON_BOARD_MEMORY_LD} ${CMAKE_SOURCE_DIR}/ld/common-cortexm.ld)
endfunction()

set(firmware_sources ${LEPTON_KAL_MAIN_SOURCES} ${LEPTON_KAL_HW_SOURCES})
list(TRANSFORM firmware_sources PREPEND ${LEPTON_SRC}/)
add_executable(lepton ${firmware_sources})
lepton_link_firmware(lepton)
if(TARGET bsp_objets)
  target_link_libraries(lepton PRIVATE bsp_objets)
endif()
find_package(Python3 REQUIRED COMPONENTS Interpreter)
add_custom_command(TARGET lepton POST_BUILD
  COMMAND ${CMAKE_OBJCOPY} -O binary $<TARGET_FILE:lepton> ${CMAKE_BINARY_DIR}/lepton.bin
  COMMAND ${CMAKE_OBJCOPY} -O ihex $<TARGET_FILE:lepton> ${CMAKE_BINARY_DIR}/lepton.hex
  COMMAND ${CMAKE_SIZE} $<TARGET_FILE:lepton>
  COMMAND ${Python3_EXECUTABLE} ${LEPTON_TOOLS}/occupation/occupation.py
          ${CMAKE_BINARY_DIR}/lepton.map --out ${CMAKE_BINARY_DIR}/lepton.occupation.txt
  BYPRODUCTS ${CMAKE_BINARY_DIR}/lepton.bin ${CMAKE_BINARY_DIR}/lepton.hex
             ${CMAKE_BINARY_DIR}/lepton.occupation.txt
  VERBATIM)

# --- référence des tests réseau (H9, EP-5) : sans LEPTON_NET_TEST_FTP_REFERENCE posée par le BSP, source
# du fichier de l'invité LEPTON_NET_TEST_FTP_FILE (/usr/<répertoire>/<nom>, image montée sous /usr) =
# src_file de l'entrée <file name="<nom>" … dest_path="<répertoire>"> du mkconf de la carte, relatif au
# trunk ; aucune entrée : erreur si la pile réseau est active (tests réseau déclarés plus bas).
if(LEPTON_NET_TEST_FTP_FILE AND NOT LEPTON_NET_TEST_FTP_REFERENCE)
  if(NOT LEPTON_NET_TEST_FTP_FILE MATCHES "^/usr/(.+)/([^/]+)$")
    message(FATAL_ERROR "LEPTON_NET_TEST_FTP_FILE « ${LEPTON_NET_TEST_FTP_FILE} » : "
                        "/usr/<répertoire>/<fichier> attendu")
  endif()
  set(ftp_dir ${CMAKE_MATCH_1})
  set(ftp_name ${CMAKE_MATCH_2})
  foreach(l IN LISTS mkconf_lines)
    if(l MATCHES "<file[ \t]" AND l MATCHES "[ \t]name=\"([^\"]*)\"")
      set(ftp_n ${CMAKE_MATCH_1})
      set(ftp_d)
      set(ftp_s)
      if(l MATCHES "dest_path=\"([^\"]*)\"")
        set(ftp_d ${CMAKE_MATCH_1})
      endif()
      if(l MATCHES "src_file=\"([^\"]*)\"")
        set(ftp_s ${CMAKE_MATCH_1})
      endif()
      if(ftp_n STREQUAL ftp_name AND ftp_d STREQUAL ftp_dir AND ftp_s)
        set(LEPTON_NET_TEST_FTP_REFERENCE ${ftp_s})
        break()
      endif()
    endif()
  endforeach()
  if(LEPTON_NET_TEST_FTP_REFERENCE)
    message(STATUS "test réseau : ${LEPTON_NET_TEST_FTP_FILE} comparé à ${LEPTON_NET_TEST_FTP_REFERENCE} "
                   "(${LEPTON_BOARD_MKCONF})")
  elseif(LEPTON_NET_STACK)
    message(FATAL_ERROR "LEPTON_NET_TEST_FTP_FILE ${LEPTON_NET_TEST_FTP_FILE} : aucune entrée "
                        "<file name=\"${ftp_name}\" dest_path=\"${ftp_dir}\"> dans ${LEPTON_BOARD_MKCONF}")
  endif()
endif()

# --- carte réelle (étape 5) : flash par OpenOCD, test de fumée sur le port série (label board) --
if(LEPTON_BOARD_OPENOCD_CFG)
  find_program(LEPTON_OPENOCD openocd)
  if(LEPTON_OPENOCD)
    add_custom_target(flash
      COMMAND ${LEPTON_OPENOCD} -f ${LEPTON_BOARD_OPENOCD_CFG}
              -c "program $<TARGET_FILE:lepton> verify reset exit"
      DEPENDS lepton USES_TERMINAL VERBATIM)
  endif()
endif()
if(LEPTON_BOARD_SERIAL_PORT AND LEPTON_OPENOCD)
  find_package(Python3 REQUIRED COMPONENTS Interpreter)
  # flash de lepton.elf puis reset par la sonde (écriture flash : étape 5, validation utilisateur),
  # démarrage observé sur la console ; T0 du banc KAL sur carte (fixture board_t0)
  add_test(NAME board.smoke_lsh
           COMMAND ${Python3_EXECUTABLE} ${CMAKE_SOURCE_DIR}/tests/smoke_lsh.py
                   --transport serial --port ${LEPTON_BOARD_SERIAL_PORT}
                   --reset-command "${LEPTON_OPENOCD} -f ${LEPTON_BOARD_OPENOCD_CFG} -c \"program $<TARGET_FILE:lepton> verify reset exit\""
                   --expect-machine ${LEPTON_BOARD_UNAME_MACHINE}
                   --command ls --command ps
                   --log ${CMAKE_BINARY_DIR}/smoke_lsh_board.log)
  set_tests_properties(board.smoke_lsh PROPERTIES
                       LABELS "board;kal;arch:${LEPTON_CPU};backend:${LEPTON_KAL_BACKEND}"
                       TIMEOUT 120 RUN_SERIAL TRUE FIXTURES_SETUP board_t0)
  # palier 7 sur carte : ping, ftpd, errno (flash de lepton.elf : le banc KAL laisse kal_bench)
  if(LEPTON_NET_STACK AND LEPTON_NET_TEST_HOST_IP)
    add_test(NAME board.net
             COMMAND ${Python3_EXECUTABLE} ${CMAKE_SOURCE_DIR}/tests/board_net.py
                     --port ${LEPTON_BOARD_SERIAL_PORT}
                     --reset-command "${LEPTON_OPENOCD} -f ${LEPTON_BOARD_OPENOCD_CFG} -c \"program $<TARGET_FILE:lepton> verify reset exit\""
                     --host-ip ${LEPTON_NET_TEST_HOST_IP} --guest-ip ${LEPTON_NET_TEST_GUEST_IP}
                     --ftp-file ${LEPTON_NET_TEST_FTP_FILE}
                     --ftp-reference ${CMAKE_SOURCE_DIR}/${LEPTON_NET_TEST_FTP_REFERENCE}
                     --errno-header ${LEPTON_SRC}/kernel/core/errno.h
                     --log ${CMAKE_BINARY_DIR}/board_net.log)
    set_tests_properties(board.net PROPERTIES
                         LABELS "board;net;arch:${LEPTON_CPU};backend:${LEPTON_KAL_BACKEND}"
                         TIMEOUT 120 RUN_SERIAL TRUE FIXTURES_REQUIRED board_t0)
  endif()
  add_subdirectory(${CMAKE_SOURCE_DIR}/tests/kal ${CMAKE_BINARY_DIR}/tests/kal)
endif()

# --- test de fumée canonique (label smoke) : démarrage → lsh → uname -a, ls, ps, second port ------
if(LEPTON_QEMU_MACHINE)
  find_program(LEPTON_QEMU_ARM qemu-system-arm REQUIRED)
  find_package(Python3 REQUIRED COMPONENTS Interpreter)
  add_test(NAME smoke.lsh
           COMMAND ${Python3_EXECUTABLE} ${CMAKE_SOURCE_DIR}/tests/smoke_lsh.py
                   --qemu ${LEPTON_QEMU_ARM} --machine ${LEPTON_QEMU_MACHINE}
                   --kernel $<TARGET_FILE:lepton> --expect-machine ${LEPTON_BOARD_UNAME_MACHINE}
                   --command ls --command ps --uart1
                   --log ${CMAKE_BINARY_DIR}/smoke_lsh_uart0.log)
  # T0 du banc KAL = fumée canonique ; T1-T8 n'ont de sens que si T0 est vert (fixture)
  set_tests_properties(smoke.lsh PROPERTIES
                       LABELS "smoke;kal;arch:${LEPTON_CPU};backend:${LEPTON_KAL_BACKEND}"
                       TIMEOUT 120 FIXTURES_SETUP kal_t0)
  add_subdirectory(${CMAKE_SOURCE_DIR}/tests/kal ${CMAKE_BINARY_DIR}/tests/kal)

  # --- palier réseau (label net) : ping et session ftpd depuis l'hôte, tap en espace de noms ----
  # Espace de noms et tap (unshare) propres à Linux : test non créé sur un hôte macOS (décision
  # 2026-10-08) ; réseau couvert sous QEMU par Debian et sur carte (étape 10).
  if(LEPTON_NET_STACK AND LEPTON_NET_TEST_FTP_FILE AND CMAKE_HOST_APPLE)
    message(STATUS "net.ping_ftpd : non créé sur un hôte macOS (tap en espace de noms, Linux seul)")
  elseif(LEPTON_NET_STACK AND LEPTON_NET_TEST_FTP_FILE)
    add_test(NAME net.ping_ftpd
             COMMAND ${Python3_EXECUTABLE} ${CMAKE_SOURCE_DIR}/tests/net_qemu.py
                     --qemu ${LEPTON_QEMU_ARM} --machine ${LEPTON_QEMU_MACHINE}
                     --kernel $<TARGET_FILE:lepton>
                     --host-ip ${LEPTON_NET_TEST_HOST_IP} --guest-ip ${LEPTON_NET_TEST_GUEST_IP}
                     --ftp-file ${LEPTON_NET_TEST_FTP_FILE}
                     --ftp-reference ${CMAKE_SOURCE_DIR}/${LEPTON_NET_TEST_FTP_REFERENCE}
                     --errno-header ${LEPTON_SRC}/kernel/core/errno.h
                     --log ${CMAKE_BINARY_DIR}/net_qemu_uart0.log)
    set_tests_properties(net.ping_ftpd PROPERTIES
                         LABELS "net;arch:${LEPTON_CPU};backend:${LEPTON_KAL_BACKEND}"
                         TIMEOUT 180 FIXTURES_REQUIRED kal_t0)
  endif()
endif()
