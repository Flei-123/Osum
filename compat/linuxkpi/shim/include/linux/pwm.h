/* SPDX-License-Identifier: GPL-2.0-only */
#ifndef LKPI_LINUX_PWM_H
#define LKPI_LINUX_PWM_H
#include <linux/device.h>
struct pwm_device;
struct pwm_chip;
enum pwm_polarity { PWM_POLARITY_NORMAL, PWM_POLARITY_INVERSED };
struct pwm_state {
	u64 period;
	u64 duty_cycle;
	enum pwm_polarity polarity;
	bool enabled;
	bool usage_power;
};
struct pwm_device *pwm_get(struct device *dev, const char *con_id);
void pwm_put(struct pwm_device *pwm);
void pwm_init_state(const struct pwm_device *pwm, struct pwm_state *state);
void pwm_get_state(const struct pwm_device *pwm, struct pwm_state *state);
int pwm_apply_might_sleep(struct pwm_device *pwm, const struct pwm_state *state);
#endif
