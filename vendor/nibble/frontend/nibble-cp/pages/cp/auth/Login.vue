<script setup lang="ts">
import TabTitle from '@/components/cp/page/TabTitle.vue'
import { Link, useForm } from '@inertiajs/vue3'
import { CircleAlert } from '@lucide/vue'
import { ref } from 'vue'
import { Alert, AlertDescription } from '@/components/ui/alert'
import { Button } from '@/components/ui/button'
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from '@/components/ui/card'
import { Input } from '@/components/ui/input'
import { Label } from '@/components/ui/label'
import PasswordInput from '@/components/cp/PasswordInput.vue'
import { useFlashToasts } from '@/lib/cp'
import { signInWithPasskey, supported } from '@/lib/passkeys'

const props = defineProps<{ flash: { notice?: string; alert?: string } }>()
useFlashToasts(() => ({ notice: props.flash.notice }))
const passkeyError = ref<string | null>(null)

async function usePasskey() {
  passkeyError.value = null
  try {
    await signInWithPasskey()
  } catch (problem) {
    passkeyError.value = problem instanceof Error ? problem.message : 'That passkey was refused.'
  }
}

const form = useForm({ email_address: '', password: '' })
</script>

<template>
  <Card>
    <TabTitle title="Sign in" />
    <CardHeader>
      <CardTitle>Sign in</CardTitle>
      <CardDescription>Sign in with your email and password.</CardDescription>
    </CardHeader>
    <CardContent>
      <form class="space-y-4" @submit.prevent="form.post('/cp/session', { onFinish: () => (form.password = '') })">
        <Alert v-if="flash.alert && !form.processing" variant="destructive">
          <CircleAlert />
          <AlertDescription>{{ flash.alert }}</AlertDescription>
        </Alert>
        <div class="space-y-2">
          <Label for="email">Email</Label>
          <Input id="email" v-model="form.email_address" type="email" autocomplete="username" required autofocus />
        </div>
        <div class="space-y-2">
          <Label for="password">Password</Label>
          <PasswordInput id="password" v-model="form.password" autocomplete="current-password" required />
        </div>
        <Button type="submit" class="w-full" :disabled="form.processing">Sign in</Button>
        <template v-if="supported()">
          <p class="text-center text-xs text-muted-foreground">Or sign in with</p>
          <Button type="button" variant="outline" class="w-full" @click="usePasskey">Passkey</Button>
          <p v-if="passkeyError" class="text-center text-sm text-destructive">{{ passkeyError }}</p>
        </template>
        <p class="text-center text-sm">
          <Link href="/cp/passwords/new" class="text-muted-foreground hover:underline">Forgot password?</Link>
        </p>
      </form>
    </CardContent>
  </Card>
</template>
