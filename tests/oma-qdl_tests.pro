QT += core gui quick quickcontrols2 testlib
CONFIG += c++17 testcase
TARGET = oma-qdl_tests
TEMPLATE = app

INCLUDEPATH += ../src

HEADERS += ../src/backend.h ../src/theme.h ../src/translator.h
SOURCES += oma-qdl_tests.cpp ../src/backend.cpp ../src/theme.cpp ../src/translator.cpp
