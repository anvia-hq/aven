import { useState } from "react";

import { Button } from "@aven/ui/button";
import {
  Dialog,
  DialogContent,
  DialogDescription,
  DialogFooter,
  DialogHeader,
  DialogTitle,
  DialogTrigger,
} from "@aven/ui/dialog";
import { Form } from "@aven/ui/form";

import { useCodexSignIn } from "../hooks/use-codex-sign-in";
import { useProviderForm } from "../hooks/use-provider-form";
import { CodexSignIn } from "./codex-sign-in";
import { PROVIDER_LABELS } from "../types";
import type { CompatiblePreset, Provider, ProviderKind } from "../types";
import { ProviderFields } from "./provider-fields";

type Props = {
  kind: ProviderKind;
  provider?: Provider;
  preset?: CompatiblePreset;
  label: string;
  prominent?: boolean;
};

export function ProviderDialog({ kind, provider, preset, label, prominent = false }: Props) {
  const [open, setOpen] = useState(false);
  const form = useProviderForm(kind, provider, () => setOpen(false), preset);
  const { compatible, azure, bedrock, vertex, subscription } = form;
  const codex = kind === "codex-subscription";
  const signIn = useCodexSignIn(provider, () => setOpen(false));
  const editing = provider !== undefined;

  return (
    <Dialog
      open={open}
      onOpenChange={(next) => {
        setOpen(next);

        if (!next) {
          signIn.cancel();
          form.reset();
        }
      }}
    >
      <DialogTrigger
        render={
          <Button variant={prominent ? "default" : "outline"} size={prominent ? "lg" : "xs"} />
        }
      >
        {label}
      </DialogTrigger>
      <DialogContent>
        <Form ref={form.formRef} onSubmit={form.submit} className="flex min-w-0 flex-col gap-4">
          <DialogHeader>
            <DialogTitle>
              {editing ? "Edit" : label} {preset?.name ?? PROVIDER_LABELS[kind]}
            </DialogTitle>
            <DialogDescription>Keys are encrypted and never shown again.</DialogDescription>
          </DialogHeader>
          {codex ? (
            <CodexSignIn
              state={signIn.state}
              connected={editing}
              onStart={() => void signIn.start()}
              onCancel={signIn.cancel}
            />
          ) : (
            <ProviderFields
              kind={kind}
              provider={provider}
              preset={preset}
              compatible={compatible}
              azure={azure}
              bedrock={bedrock}
              vertex={vertex}
              subscription={subscription}
              wireProtocol={form.wireProtocol}
              catalogVendor={form.catalogVendor}
              customModels={form.customModels}
              onWireProtocolChange={form.changeWireProtocol}
              onCatalogVendorChange={form.changeCatalogVendor}
              onCustomModelsChange={form.changeCustomModels}
              layout="stack"
            />
          )}
          {!codex && (
            <DialogFooter>
              <Button type="submit" disabled={form.submitting}>
                {editing ? "Save changes" : "Add provider"}
              </Button>
            </DialogFooter>
          )}
        </Form>
      </DialogContent>
    </Dialog>
  );
}
