# kernel/user/services

Client side of the service interface (`svcosum` calls, `svcreply`/`dlgreply` answers), linked by apps and daemons.
`svcroot.fi` is the one place that knows where an account's service files live. The wire format is in `lib/services`. `tools/arch/layers.py` treats this folder as layer `base`. Gates `arch`, `svcconf`.
