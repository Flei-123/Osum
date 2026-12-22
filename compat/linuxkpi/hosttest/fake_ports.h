// SPDX-License-Identifier: GPL-2.0-only
#ifndef LKPI_HOSTTEST_FAKE_PORTS_H
#define LKPI_HOSTTEST_FAKE_PORTS_H

/* Makes in/out instructions of the linked modules hit an empty bus instead of faulting. */
void fake_ports_install(void);

#endif
