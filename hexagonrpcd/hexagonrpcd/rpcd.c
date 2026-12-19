/*
 * FastRPC Example
 *
 * Copyright (C) 2023 The Sensor Shell Contributors
 *
 * This file is part of sensh.
 *
 * Sensh is free software: you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation, either version 3 of the License, or
 * (at your option) any later version.
 *
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU General Public License for more details.
 *
 * You should have received a copy of the GNU General Public License
 * along with this program.  If not, see <https://www.gnu.org/licenses/>.
 */

#include <errno.h>
#include <fcntl.h>
#include <libhexagonrpc/error.h>
#include <libhexagonrpc/handle.h>
#include <libhexagonrpc/interface/remotectl.h>
#include <libhexagonrpc/session.h>
#include <misc/fastrpc.h>
#include <unistd.h>
#include <signal.h>
#include <stdbool.h>
#include <stdio.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <sys/types.h>

#include "apps_mem.h"
#include "apps_std.h"
#include "hexagonfs.h"
#include "interface/adsp_default_listener.h"
#include "listener.h"
#include "localctl.h"
#include "rpcd_builder.h"

static int register_fastrpc_listener(int fd)
{
	uint32_t hdl;
	char err[256];
	int ret;

	ret = hexagonrpc_open(fd, "adsp_default_listener", &hdl, 256, err);
	if (ret) {
		fprintf(stderr, "Could not open remote interface: %s\n", err);
		return 1;
	}

	ret = adsp_default_listener_register(fd, hdl);
	if (ret) {
		fprintf(stderr, "Could not register ADSP default listener\n");
		goto err;
	}

err:
	hexagonrpc_close(fd, hdl);
	return ret;
}

static void print_usage(const char *argv0)
{
	printf("Usage: %s [options] -f DEVICE\n\n", argv0);
	printf("Server for FastRPC remote procedure calls from Qualcomm DSPs\n\n"
	       "Options:\n"
	       "\t-c SHELL\t\tCreate a new pd running the specified ELF\n"
	       "\t-d DSP\t\tDSP name (default: "")\n"
	       "\t-f DEVICE\tFastRPC device node to attach to\n"
	       "\t-p PROGRAM\tRun client program with shared file descriptor\n"
	       "\t-R DIR\t\tRoot directory of served files (default: /usr/share/qcom/)\n"
	       "\t-s\t\tAttach to sensorspd\n"
	       "\t-h\t\tPrint help and exit\n");
}

static int create_shell_pd(int fd, const char *create_shell)
{
	char *buf;
	int shellfd, ret;
	struct stat stats;
	struct fastrpc_alloc_dma_buf dmabuf;
	long page_size;
	struct fastrpc_init_create init = {
		.attrs = 0,
		.siglen = 0,
	};

	shellfd = open(create_shell, O_RDONLY);
	if (shellfd == -1) {
		fprintf(stderr, "Could not open %s: %s\n",
			create_shell, strerror(errno));
		return -1;
	}

	ret = fstat(shellfd, &stats);
	if (ret == -1)
		goto err_close_fd;

	page_size = sysconf(_SC_PAGE_SIZE);
	dmabuf.size = (stats.st_size + page_size - 1) & ~(page_size - 1);
	dmabuf.flags = 0;

	ret = ioctl(fd, FASTRPC_IOCTL_ALLOC_DMA_BUFF, &dmabuf);
	if (ret)
		goto err_close_fd;

	buf = mmap(NULL, dmabuf.size, PROT_WRITE, MAP_SHARED, dmabuf.fd, 0);
	if (buf == MAP_FAILED) {
		ret = -1;
		goto err_close_dmabuf;
	}

	read(shellfd, buf, stats.st_size);

	init.file = (__u64) buf;
	init.filefd = dmabuf.fd;
	init.filelen = stats.st_size;

	ret = ioctl(fd, FASTRPC_IOCTL_INIT_CREATE, &init);

	munmap(buf, dmabuf.size);
err_close_dmabuf:
	close(dmabuf.fd);
err_close_fd:
	close(shellfd);

	return ret;
}

static int setup_environment(int fd)
{
	char *buf;
	int ret;

	buf = malloc(256);
	if (buf == NULL) {
		perror("Could not format file descriptor");
		return 1;
	}

	snprintf(buf, 256, "%d", fd);
	buf[255] = '\0';

	ret = setenv("HEXAGONRPC_FD", buf, 1);

	free(buf);

	return ret;
}

static int terminate_clients(size_t n_pids, const pid_t *pids)
{
	size_t i;

	for (i = 0; i < n_pids; i++) {
		kill(pids[i], SIGTERM);
	}

	return 0;
}

static int start_clients(size_t n_progs, const char **progs, pid_t *pids)
{
	size_t i;

	for (i = 0; i < n_progs; i++) {
		pids[i] = fork();
		if (pids[i] == -1) {
			perror("Could not fork process");
			terminate_clients(i, pids);
			return 1;
		}

		if (pids[i] == 0) {
			execl("/usr/bin/env", "/usr/bin/env", progs[i], (const char *) NULL);
			exit(1);
		}
	}

	return 0;
}

/* Local FastRPC interface "sns_registry": the SLPI sensor_process asks the
 * AP for Android-style sensor properties through remotectl.  Only
 * get_property(prop_name) is provided by vendor libsns_registry_skel.so.
 */
static uint32_t sns_registry_get_property(void *data,
					  const struct fastrpc_io_buffer *inbufs,
					  struct fastrpc_io_buffer *outbufs)
{
	const char *name = inbufs[1].p;
	char *val = outbufs[0].p;
	size_t cap = outbufs[0].s;
	const char *reply = "";

	if (!strcmp(name, "hw_platform"))
		reply = "THYME";
	else if (!strcmp(name, "soc_id"))
		reply = "356";
	else if (!strcmp(name, "family"))
		reply = "SM8250";
	else if (!strcmp(name, "revision") || !strcmp(name, "platform_subtype") ||
		 !strcmp(name, "platform_subtype_id") || !strcmp(name, "platform_version"))
		reply = "0";
	else if (strstr(name, "enable.property1"))
		reply = "/mnt/vendor/persist/sensors/registry/file2";
	else if (strstr(name, "enable.property"))
		reply = "/mnt/vendor/persist/sensors/registry/file1";
	else if (strstr(name, "debug"))
		reply = "0";

	fprintf(stderr, "sns_registry: get_property(%s) -> '%s'\n", name, reply);
	if (cap)
		snprintf(val, cap, "%s", reply);
	return 0;
}

static struct hrpc_arg_def_interp4 sns_registry_get_property_args[] = {
	{ HRPC_ARG_BLOB_SEQ, sizeof(char) },
	{ HRPC_ARG_OUT_BLOB, 92 },
};

static const struct hrpc_method_def_interp4 sns_registry_get_property_def = {
	.msg_id = 0,
	.n_args = HRPC_ARRAY_SIZE(sns_registry_get_property_args),
	.args = sns_registry_get_property_args,
	.n_inner_types = 0,
	.inner_types = NULL,
};

static const struct fastrpc_function_impl sns_registry_procs[] = {
	{
		.def = &sns_registry_get_property_def,
		.impl = sns_registry_get_property,
	},
};

static struct fastrpc_interface sns_registry_iface = {
	.name = "sns_registry",
	.n_procs = 1,
	.procs = sns_registry_procs,
};

const char *g_hexagonfs_root = NULL;

static void *start_reverse_tunnel(int fd, const char *device_dir, const char *dsp)
{
	struct fastrpc_interface **ifaces;
	struct hexagonfs_dirent *root_dir;
	size_t n_ifaces = 4;
	int ret;

	ifaces = malloc(sizeof(struct fastrpc_interface) * n_ifaces);
	if (ifaces == NULL)
		return NULL;

	g_hexagonfs_root = device_dir;
	root_dir = construct_root_dir(device_dir, dsp);

	/*
	 * The apps_remotectl interface patiently waits for this function to
	 * fully populate the ifaces array as long as it receives a pointer to
	 * it.
	 */
	ifaces[REMOTECTL] = fastrpc_localctl_init(n_ifaces, ifaces);

	// Dynamic interfaces with no hardcoded handle
	ifaces[1] = fastrpc_apps_std_init(root_dir);
	ifaces[2] = fastrpc_apps_mem_init(fd);
	ifaces[3] = &sns_registry_iface;

	ret = register_fastrpc_listener(fd);
	if (ret)
		goto err;

	run_fastrpc_listener(fd, n_ifaces, ifaces);

	fastrpc_localctl_deinit(ifaces[REMOTECTL]);

	free(ifaces);

	return NULL;

err:
	free(ifaces);

	return NULL;
}

static char *read_sysfs_file(const char *path, struct stat *file_stat)
{
	char *contents = NULL;
	int fd, res, n_bytes;

	fd = open(path, O_RDONLY);
	if (fd == -1)
		return NULL;

	res = fstat(fd, file_stat);
	if (res)
		goto close_fd;

	contents = malloc(file_stat->st_size);
	if (contents == NULL)
		goto close_fd;

	n_bytes = read(fd, contents, file_stat->st_size);
	if (n_bytes != file_stat->st_size) {
		free(contents);
		contents = NULL;
	}

close_fd:
	close(fd);

	return contents;
}

/*
 * Guesses the device's HexagonFS directory from the model and compatible
 * properties in the device-tree.
 *
 * The vendor name is guessed by splitting the model property at the first
 * space to preserve the canonical capitalization of the name.
 *
 * The SoC name is assumed to be part of the first property in the compatible
 * list that starts with "qcom,".
 *
 * Finally, all compatible entries are split at the first , and the all
 * right-hand sides of the entry considered as the codename.
 *
 * It returns the first guessed combination of all 3 for which a path exists
 * at /usr/share/qcom/{soc}/{vendor}/{codename}.
 * If no match is found, a null pointer is returned.
 */
static char *guess_device_directory_from_compatible(void)
{
	char *compatible_ptr, *device_name, *model_ptr, *orig_compatible_ptr,
		*end_of_vendor_name, *vendor_name;
	char *chipset_name = NULL;
	char *ret = NULL;
	struct stat compatible_stat, model_stat;

	compatible_ptr = read_sysfs_file("/proc/device-tree/compatible",
					 &compatible_stat);
	if (compatible_ptr == NULL)
		return NULL;
	orig_compatible_ptr = compatible_ptr;

	model_ptr = read_sysfs_file("/proc/device-tree/model", &model_stat);
	if (model_ptr == NULL)
		goto free_compatible;

	end_of_vendor_name = strchr(model_ptr, ' ');
	if (end_of_vendor_name == NULL)
		end_of_vendor_name = model_ptr + model_stat.st_size - 1;
	vendor_name = strndup(model_ptr, end_of_vendor_name - model_ptr);
	if (vendor_name == NULL)
		goto free_model;

	while (compatible_ptr < orig_compatible_ptr + compatible_stat.st_size) {
		if (strncmp("qcom,", compatible_ptr, sizeof("qcom,") - 1) == 0) {
			chipset_name = compatible_ptr + sizeof("qcom,") - 1;
			break;
		}

		compatible_ptr += strlen(compatible_ptr) + 1;
	}

	if (chipset_name == NULL)
		goto free_model;

	compatible_ptr = orig_compatible_ptr;
	while (compatible_ptr < orig_compatible_ptr + compatible_stat.st_size) {
		char *try_path = NULL;

		device_name = strchr(compatible_ptr, ',');
		if (device_name == NULL)
			continue;
		device_name += 1;

		if (asprintf(&try_path, "/usr/share/qcom/%s/%s/%s",
			     chipset_name, vendor_name, device_name) < 0)
			goto free_model;

		if (!access(try_path, R_OK)) {
			ret = try_path;
			break;
		}

		free(try_path);

		compatible_ptr += strlen(compatible_ptr) + 1;
	}

free_model:
	free(model_ptr);
free_compatible:
	free(orig_compatible_ptr);

	return ret;
}

int main(int argc, char* argv[])
{
	char *fastrpc_node = NULL;
	const char *device_dir = "/usr/share/qcom/";
	const char *dsp = "";
	const char *create_shell = NULL;
	const char *guessed_device_dir;
	const char **progs;
	pid_t *pids;
	size_t n_progs = 0;
	int fd, ret, opt;
	bool attach_sns = false;

	progs = malloc(sizeof(const char *) * argc);
	if (progs == NULL) {
		perror("Could not list client programs");
		return 1;
	}

	pids = malloc(sizeof(pid_t) * argc);
	if (pids == NULL) {
		perror("Could not list client PIDs");
		goto err_free_progs;
	}

	guessed_device_dir = guess_device_directory_from_compatible();
	if (guessed_device_dir != NULL)
		device_dir = guessed_device_dir;

	while ((opt = getopt(argc, argv, "c:d:f:p:R:sh")) != -1) {
		switch (opt) {
			case 'c':
				create_shell = optarg;
				break;
			case 'd':
				dsp = optarg;
				break;
			case 'f':
				fastrpc_node = optarg;
				break;
			case 'p':
				progs[n_progs] = optarg;
				n_progs++;
				break;
			case 'R':
				device_dir = optarg;
				break;
			case 's':
				attach_sns = true;
				break;
			case 'h':
				print_usage(argv[0]);
				goto free_pids;
				break;
			default:
				print_usage(argv[0]);
				goto err_free_pids;
		}
	}

	if (!fastrpc_node) {
		print_usage(argv[0]);
		goto err_free_pids;
	}

	printf("Starting %s (%s) on %s\n", argv[0], attach_sns? "INIT_ATTACH_SNS": "INIT_ATTACH", fastrpc_node);

	fd = open(fastrpc_node, O_RDWR);
	if (fd < 0) {
		fprintf(stderr, "Could not open FastRPC node (%s): %s\n", fastrpc_node, strerror(errno));
		goto err_free_pids;
	}

	if (attach_sns)
		ret = ioctl(fd, FASTRPC_IOCTL_INIT_ATTACH_SNS, NULL);
	else if (create_shell != NULL)
		ret = create_shell_pd(fd, create_shell);
	else
		ret = ioctl(fd, FASTRPC_IOCTL_INIT_ATTACH, NULL);
	if (ret) {
		fprintf(stderr, "Could not attach to FastRPC node: %s\n", strerror(errno));
		goto err_close_dev;
	}
	fprintf(stderr, "hexagonrpcd: FastRPC attach OK (sns=%d)\n", attach_sns);

	ret = setup_environment(fd);
	if (ret) {
		perror("Could not setup environment variables");
		goto err_close_dev;
	}

	ret = start_clients(n_progs, progs, pids);
	if (ret)
		goto err_close_dev;

	start_reverse_tunnel(fd, device_dir, dsp);

	terminate_clients(n_progs, pids);

	close(fd);
free_pids:
	free(pids);
	free(progs);

	return 0;

err_close_dev:
	close(fd);
err_free_pids:
	free(pids);
err_free_progs:
	free(progs);
	return 4;
}
