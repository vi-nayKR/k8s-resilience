.PHONY: validate cluster gameday clean

validate:
	./scripts/validate.sh

cluster:
	./scripts/cluster-up.sh

gameday:
	KEEP_CLUSTER=1 ./scripts/ci-gameday.sh

clean:
	kind delete cluster --name reliability-gamedays

