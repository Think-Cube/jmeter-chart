{{/* Chart name, truncated to fit Kubernetes name limits. */}}
{{- define "jmeter.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/* Release-qualified name used as the prefix of every resource. */}}
{{- define "jmeter.fullname" -}}
{{- if .Values.fullnameOverride }}
{{- .Values.fullnameOverride | trunc 63 | trimSuffix "-" }}
{{- else }}
{{- $name := default .Chart.Name .Values.nameOverride }}
{{- if contains $name .Release.Name }}
{{- .Release.Name | trunc 63 | trimSuffix "-" }}
{{- else }}
{{- printf "%s-%s" .Release.Name $name | trunc 63 | trimSuffix "-" }}
{{- end }}
{{- end }}
{{- end }}

{{/* Name of the server StatefulSet and its headless Service; short enough for pod names with an ordinal. */}}
{{- define "jmeter.serverName" -}}
{{- printf "%s-server" (include "jmeter.fullname" . | trunc 45 | trimSuffix "-") }}
{{- end }}

{{/* Comma-separated DNS names of the servers, for -R. */}}
{{- define "jmeter.remoteHosts" -}}
{{- $server := include "jmeter.serverName" . }}
{{- $hosts := list }}
{{- range $i := until (int .Values.server.replicaCount) }}
{{- $hosts = append $hosts (printf "%s-%d.%s" $server $i $server) }}
{{- end }}
{{- join "," $hosts }}
{{- end }}

{{- define "jmeter.chart" -}}
{{- printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" }}
{{- end }}

{{- define "jmeter.labels" -}}
helm.sh/chart: {{ include "jmeter.chart" . }}
{{ include "jmeter.selectorLabels" . }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
{{- end }}

{{- define "jmeter.selectorLabels" -}}
app.kubernetes.io/name: {{ include "jmeter.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end }}

{{- define "jmeter.serviceAccountName" -}}
{{- if .Values.serviceAccount.create }}
{{- default (include "jmeter.fullname" .) .Values.serviceAccount.name }}
{{- else }}
{{- default "default" .Values.serviceAccount.name }}
{{- end }}
{{- end }}

{{- define "jmeter.planConfigMap" -}}
{{- default (printf "%s-plan" (include "jmeter.fullname" . | trunc 58 | trimSuffix "-")) .Values.testPlan.existingConfigMap }}
{{- end }}

{{- define "jmeter.resultsClaim" -}}
{{- default (printf "%s-results" (include "jmeter.fullname" . | trunc 55 | trimSuffix "-")) .Values.results.persistence.existingClaim }}
{{- end }}

{{- define "jmeter.image" -}}
{{- if .Values.image.digest }}
{{- printf "%s@%s" .Values.image.repository .Values.image.digest }}
{{- else }}
{{- printf "%s:%s" .Values.image.repository .Values.image.tag }}
{{- end }}
{{- end }}

{{/* Settings every JMeter container shares: the RMI address, writable directories and the plan. */}}
{{- define "jmeter.podIPEnv" -}}
- name: POD_IP
  valueFrom:
    fieldRef:
      fieldPath: status.podIP
{{- end }}

{{- define "jmeter.scratchMounts" -}}
- name: work
  mountPath: /work
- name: tmp
  mountPath: /tmp
{{- end }}

{{- define "jmeter.scratchVolumes" -}}
- name: work
  emptyDir: {}
- name: tmp
  emptyDir: {}
{{- end }}
