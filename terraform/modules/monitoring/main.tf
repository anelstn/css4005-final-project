data "aws_region" "current" {}

# ---------------- central logs ----------------
resource "aws_cloudwatch_log_group" "app" {
  name              = "/${var.prefix}/app"
  retention_in_days = var.log_retention_days
}
resource "aws_cloudwatch_log_group" "db" {
  name              = "/${var.prefix}/db"
  retention_in_days = var.log_retention_days
}
resource "aws_cloudwatch_log_group" "nodes" {
  name              = "/${var.prefix}/nodes"
  retention_in_days = var.log_retention_days
}

# Saved Logs Insights queries. Replace the id in the console with the one you follow.
resource "aws_cloudwatch_query_definition" "trace_request" {
  name            = "${var.prefix}/follow-one-request_id"
  log_group_names = [aws_cloudwatch_log_group.app.name]
  query_string    = <<-Q
    fields @timestamp, kubernetes.pod_name, kubernetes.host, method, path, status, duration_ms, request_id
    | filter request_id like /REPLACE_WITH_REQUEST_ID/
    | sort @timestamp asc
  Q
}
resource "aws_cloudwatch_query_definition" "errors_5xx" {
  name            = "${var.prefix}/app-5xx-per-minute"
  log_group_names = [aws_cloudwatch_log_group.app.name]
  query_string    = <<-Q
    filter status >= 500
    | stats count(*) as errors by bin(1m), path
    | sort errors desc
  Q
}
resource "aws_cloudwatch_query_definition" "slow" {
  name            = "${var.prefix}/slowest-requests"
  log_group_names = [aws_cloudwatch_log_group.app.name]
  query_string    = <<-Q
    filter ispresent(duration_ms)
    | stats pct(duration_ms, 95) as p95, count(*) as n by path
    | sort p95 desc
  Q
}

# ---------------- notifications ----------------
# Not KMS-encrypted on purpose: CloudWatch alarms cannot publish to a topic encrypted
# with the AWS-managed aws/sns key, and a customer key costs $1/month (accepted finding).
#trivy:ignore:AVD-AWS-0095
resource "aws_sns_topic" "alerts" {
  name = "${var.prefix}-alerts"
}

resource "aws_sns_topic_subscription" "email" {
  count     = var.alert_email == "" ? 0 : 1
  topic_arn = aws_sns_topic.alerts.arn
  protocol  = "email"
  endpoint  = var.alert_email
}

locals {
  actions = [aws_sns_topic.alerts.arn]
}

# ---------------- alarms (variant thresholds) ----------------
resource "aws_cloudwatch_metric_alarm" "agents_cpu" {
  alarm_name          = "${var.prefix}-k3s-agents-cpu-above-${var.alert_cpu_pct}"
  alarm_description   = "Average CPU of the k3s agent ASG above ${var.alert_cpu_pct}% (variant alert_cpu_pct)"
  namespace           = "AWS/EC2"
  metric_name         = "CPUUtilization"
  dimensions          = { AutoScalingGroupName = var.asg_name }
  statistic           = "Average"
  period              = 300
  evaluation_periods  = 1
  threshold           = var.alert_cpu_pct
  comparison_operator = "GreaterThanThreshold"
  alarm_actions       = local.actions
  ok_actions          = local.actions
}

resource "aws_cloudwatch_metric_alarm" "server_cpu" {
  alarm_name          = "${var.prefix}-k3s-server-cpu-above-${var.alert_cpu_pct}"
  namespace           = "AWS/EC2"
  metric_name         = "CPUUtilization"
  dimensions          = { InstanceId = var.server_id }
  statistic           = "Average"
  period              = 300
  evaluation_periods  = 1
  threshold           = var.alert_cpu_pct
  comparison_operator = "GreaterThanThreshold"
  alarm_actions       = local.actions
  ok_actions          = local.actions
}

resource "aws_cloudwatch_metric_alarm" "http_5xx" {
  alarm_name          = "${var.prefix}-5xx-above-${var.alert_5xx_per_min}-per-min"
  alarm_description   = "Target + ALB 5xx responses per minute above ${var.alert_5xx_per_min} (variant alert_5xx_per_min)"
  comparison_operator = "GreaterThanThreshold"
  threshold           = var.alert_5xx_per_min
  evaluation_periods  = 1
  treat_missing_data  = "notBreaching"
  alarm_actions       = local.actions
  ok_actions          = local.actions

  metric_query {
    id          = "total"
    expression  = "FILL(t5xx,0) + FILL(e5xx,0)"
    label       = "5xx per minute"
    return_data = true
  }
  metric_query {
    id = "t5xx"
    metric {
      namespace   = "AWS/ApplicationELB"
      metric_name = "HTTPCode_Target_5XX_Count"
      dimensions  = { LoadBalancer = var.alb_arn_suffix }
      period      = 60
      stat        = "Sum"
    }
  }
  metric_query {
    id = "e5xx"
    metric {
      namespace   = "AWS/ApplicationELB"
      metric_name = "HTTPCode_ELB_5XX_Count"
      dimensions  = { LoadBalancer = var.alb_arn_suffix }
      period      = 60
      stat        = "Sum"
    }
  }
}

resource "aws_cloudwatch_metric_alarm" "unhealthy_targets" {
  alarm_name          = "${var.prefix}-unhealthy-targets"
  namespace           = "AWS/ApplicationELB"
  metric_name         = "UnHealthyHostCount"
  dimensions          = { LoadBalancer = var.alb_arn_suffix, TargetGroup = var.tg_arn_suffix }
  statistic           = "Maximum"
  period              = 60
  evaluation_periods  = 2
  threshold           = 0
  comparison_operator = "GreaterThanThreshold"
  alarm_actions       = local.actions
  ok_actions          = local.actions
}

resource "aws_cloudwatch_metric_alarm" "p95_latency" {
  alarm_name          = "${var.prefix}-p95-latency-above-1s"
  namespace           = "AWS/ApplicationELB"
  metric_name         = "TargetResponseTime"
  dimensions          = { LoadBalancer = var.alb_arn_suffix }
  extended_statistic  = "p95"
  period              = 60
  evaluation_periods  = 3
  threshold           = 1
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"
  alarm_actions       = local.actions
  ok_actions          = local.actions
}

resource "aws_cloudwatch_metric_alarm" "replication_lag" {
  alarm_name          = "${var.prefix}-mysql-replication-lag-above-60s"
  alarm_description   = "Replica behind the primary (or replication stopped = 99999)"
  namespace           = "CampusJobs/DB"
  metric_name         = "ReplicationLagSeconds"
  dimensions          = { Project = var.prefix, Role = "replica" }
  statistic           = "Maximum"
  period              = 60
  evaluation_periods  = 3
  threshold           = 60
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "breaching"
  alarm_actions       = local.actions
  ok_actions          = local.actions
}

resource "aws_cloudwatch_metric_alarm" "db_disk" {
  for_each            = var.db_instance_ids
  alarm_name          = "${var.prefix}-mysql-${each.key}-data-disk-above-80pct"
  namespace           = "CampusJobs/Nodes"
  metric_name         = "disk_used_percent"
  dimensions          = { InstanceId = each.value, path = "/var/lib/mysql", fstype = "xfs" }
  statistic           = "Maximum"
  period              = 300
  evaluation_periods  = 1
  threshold           = 80
  comparison_operator = "GreaterThanThreshold"
  alarm_actions       = local.actions
  ok_actions          = local.actions
}

# ---------------- dashboard ----------------
locals {
  r   = data.aws_region.current.region
  alb = var.alb_arn_suffix
}

resource "aws_cloudwatch_dashboard" "main" {
  dashboard_name = "${var.prefix}-platform"
  dashboard_body = jsonencode({
    widgets = [
      { type = "text", x = 0, y = 0, width = 24, height = 1,
      properties = { markdown = "## ${var.prefix} · Campus Job Board · ALB → k3s → MySQL" } },
      { type = "metric", x = 0, y = 1, width = 8, height = 6, properties = {
        title   = "ALB requests / min", region = local.r, stat = "Sum", period = 60,
        metrics = [["AWS/ApplicationELB", "RequestCount", "LoadBalancer", local.alb]]
      } },
      { type = "metric", x = 8, y = 1, width = 8, height = 6, properties = {
        title = "5xx / min (alarm at ${var.alert_5xx_per_min})", region = local.r, stat = "Sum", period = 60,
        metrics = [
          ["AWS/ApplicationELB", "HTTPCode_Target_5XX_Count", "LoadBalancer", local.alb],
          ["AWS/ApplicationELB", "HTTPCode_ELB_5XX_Count", "LoadBalancer", local.alb],
        ],
        annotations = { horizontal = [{ value = var.alert_5xx_per_min, label = "alert" }] }
      } },
      { type = "metric", x = 16, y = 1, width = 8, height = 6, properties = {
        title = "Latency p50 / p95 (s)", region = local.r, period = 60,
        metrics = [
          ["AWS/ApplicationELB", "TargetResponseTime", "LoadBalancer", local.alb, { stat = "p50" }],
          ["AWS/ApplicationELB", "TargetResponseTime", "LoadBalancer", local.alb, { stat = "p95" }],
        ]
      } },
      { type = "metric", x = 0, y = 7, width = 8, height = 6, properties = {
        title = "Node CPU % (alarm at ${var.alert_cpu_pct})", region = local.r, stat = "Average", period = 300,
        metrics = [
          ["AWS/EC2", "CPUUtilization", "AutoScalingGroupName", var.asg_name, { label = "agents (ASG avg)" }],
          ["AWS/EC2", "CPUUtilization", "InstanceId", var.server_id, { label = "server" }],
        ],
        annotations = { horizontal = [{ value = var.alert_cpu_pct, label = "alert" }] }
      } },
      { type = "metric", x = 8, y = 7, width = 8, height = 6, properties = {
        title   = "Node memory used %", region = local.r, stat = "Average", period = 300,
        metrics = [[{ expression = "SEARCH('{CampusJobs/Nodes,InstanceId} MetricName=\"mem_used_percent\"', 'Average', 300)", id = "m" }]]
      } },
      { type = "metric", x = 16, y = 7, width = 8, height = 6, properties = {
        title = "Agents in ASG / healthy targets", region = local.r, period = 60,
        metrics = [
          ["AWS/AutoScaling", "GroupInServiceInstances", "AutoScalingGroupName", var.asg_name, { stat = "Maximum" }],
          ["AWS/ApplicationELB", "HealthyHostCount", "TargetGroup", var.tg_arn_suffix, "LoadBalancer", local.alb, { stat = "Minimum" }],
          ["AWS/ApplicationELB", "UnHealthyHostCount", "TargetGroup", var.tg_arn_suffix, "LoadBalancer", local.alb, { stat = "Maximum" }],
        ]
      } },
      { type = "metric", x = 0, y = 13, width = 8, height = 6, properties = {
        title   = "MySQL replication lag (s)", region = local.r, stat = "Maximum", period = 60,
        metrics = [["CampusJobs/DB", "ReplicationLagSeconds", "Project", var.prefix, "Role", "replica"]]
      } },
      { type = "metric", x = 8, y = 13, width = 8, height = 6, properties = {
        title = "MySQL connections", region = local.r, stat = "Average", period = 60,
        metrics = [
          ["CampusJobs/DB", "ThreadsConnected", "Project", var.prefix, "Role", "primary"],
          ["CampusJobs/DB", "ThreadsConnected", "Project", var.prefix, "Role", "replica"],
        ]
      } },
      { type = "metric", x = 16, y = 13, width = 8, height = 6, properties = {
        title   = "MySQL data disk used %", region = local.r, stat = "Maximum", period = 300,
        metrics = [for k, id in var.db_instance_ids : ["CampusJobs/Nodes", "disk_used_percent", "InstanceId", id, "path", "/var/lib/mysql", "fstype", "xfs", { label = k }]]
      } },
      { type = "log", x = 0, y = 19, width = 24, height = 6, properties = {
        title = "App requests by status (last hour)", region = local.r, view = "timeSeries",
        query = "SOURCE '/${var.prefix}/app' | filter ispresent(status) | stats count(*) by bin(1m), status"
      } },
      { type = "alarm", x = 0, y = 25, width = 24, height = 4, properties = {
        title = "Alarms", alarms = concat([
          aws_cloudwatch_metric_alarm.agents_cpu.arn, aws_cloudwatch_metric_alarm.server_cpu.arn,
          aws_cloudwatch_metric_alarm.http_5xx.arn, aws_cloudwatch_metric_alarm.unhealthy_targets.arn,
          aws_cloudwatch_metric_alarm.p95_latency.arn, aws_cloudwatch_metric_alarm.replication_lag.arn,
        ], [for a in aws_cloudwatch_metric_alarm.db_disk : a.arn])
      } },
    ]
  })
}

# ---------------- budget at the variant cap (not available on Learner Lab) ----------------
resource "aws_budgets_budget" "monthly" {
  count        = var.lab_mode ? 0 : 1
  name         = "${var.prefix}-monthly-${var.monthly_budget_usd}usd"
  budget_type  = "COST"
  limit_amount = tostring(var.monthly_budget_usd)
  limit_unit   = "USD"
  time_unit    = "MONTHLY"

  dynamic "notification" {
    for_each = [50, 80, 100]
    content {
      comparison_operator        = "GREATER_THAN"
      threshold                  = notification.value
      threshold_type             = "PERCENTAGE"
      notification_type          = notification.value == 100 ? "FORECASTED" : "ACTUAL"
      subscriber_email_addresses = var.alert_email == "" ? [] : [var.alert_email]
      subscriber_sns_topic_arns  = [aws_sns_topic.alerts.arn]
    }
  }
}