#pragma once

#include <QStringList>

class Backend;

// Headless commands for agents and scripts. All output is JSON on stdout and
// all errors go to stderr, with 0/1 as the exit status.
int runCli(Backend &backend, const QStringList &arguments);
