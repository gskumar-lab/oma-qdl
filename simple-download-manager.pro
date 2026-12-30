QT += core gui network dbus qml quick quickcontrols2

CONFIG += c++17 release
DEFINES += SDM_SOURCE_DIR=\\\"$$PWD\\\"
TARGET = simple-download-manager
TEMPLATE = app

HEADERS += \
    src/backend.h \
    src/cli.h \
    src/portalpicker.h \
    src/theme.h \
    src/translator.h

SOURCES += \
    src/main.cpp \
    src/backend.cpp \
    src/cli.cpp \
    src/portalpicker.cpp \
    src/theme.cpp \
    src/translator.cpp

RESOURCES += src/resources.qrc
