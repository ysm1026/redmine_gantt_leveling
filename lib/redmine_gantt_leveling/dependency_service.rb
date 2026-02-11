# frozen_string_literal: true

require 'tsort'

module RedmineGanttLeveling
  # Custom error for cyclic dependency detection
  class CyclicDependencyError < StandardError
    def initialize(msg = nil)
      super(msg || I18n.t('error_cyclic_dependency'))
    end
  end

  class DependencyService
    include TSort

    # Dependency relation types that affect scheduling
    DEPENDENCY_TYPES = [
      IssueRelation::TYPE_PRECEDES,
      IssueRelation::TYPE_BLOCKS
    ].freeze

    def initialize(issues)
      @issues = issues
      @issue_ids = issues.map(&:id).to_set
      @issues_by_id = issues.index_by(&:id)
      @external_predecessors = {}  # issue_id => [external Issue objects]
      build_graphs
    end

    # Get the dependency graph (issue_id => [dependent_issue_ids])
    def dependency_graph
      @graph
    end

    # Get predecessor issue IDs for a given issue
    def predecessors(issue)
      issue_id = issue.is_a?(Issue) ? issue.id : issue
      @reverse_graph[issue_id] || []
    end

    # Get predecessor Issue objects for a given issue (internal only)
    def predecessor_issues(issue)
      predecessors(issue).map { |id| @issues_by_id[id] }.compact
    end

    # Get external predecessor Issues (outside the filtered set)
    def external_predecessor_issues(issue)
      issue_id = issue.is_a?(Issue) ? issue.id : issue
      @external_predecessors[issue_id] || []
    end

    # Get successor issue IDs for a given issue
    def successors(issue)
      issue_id = issue.is_a?(Issue) ? issue.id : issue
      @graph[issue_id] || []
    end

    # Perform topological sort on the issues
    # Returns array of issue IDs in dependency order
    def topological_sort
      begin
        tsort
      rescue TSort::Cyclic => e
        raise CyclicDependencyError.new
      end
    end

    # Check if there is a cyclic dependency
    def has_cyclic_dependency?
      topological_sort
      false
    rescue CyclicDependencyError
      true
    end

    # Get issues sorted by dependency order
    def sorted_issues
      topological_sort.map { |id| @issues_by_id[id] }.compact
    end

    # Get the latest due date among predecessors
    def max_predecessor_due_date(issue)
      pred_issues = predecessor_issues(issue)
      return nil if pred_issues.empty?

      due_dates = pred_issues.map(&:due_date).compact
      due_dates.max
    end

    private

    # TSort interface: iterate over all nodes
    def tsort_each_node(&block)
      @issue_ids.each(&block)
    end

    # TSort interface: iterate over children of a node
    # We use reverse_graph here because:
    # - TSort processes children before parents
    # - We want predecessors (tasks that must be done first) to be processed first
    # - So we treat predecessors as "children" in the TSort graph
    def tsort_each_child(node, &block)
      (@reverse_graph[node] || []).each(&block)
    end

    # Build both forward and reverse dependency graphs
    def build_graphs
      @graph = Hash.new { |h, k| h[k] = [] }
      @reverse_graph = Hash.new { |h, k| h[k] = [] }

      # Initialize all issue IDs in both graphs
      @issue_ids.each do |id|
        @graph[id]
        @reverse_graph[id]
      end

      # Return early if no issues
      return if @issue_ids.empty?

      # Convert to array for efficient query (Set doesn't work well with IN clause)
      issue_ids_array = @issue_ids.to_a

      # Load all relevant relations where at least one side is in our issue set
      # This includes both internal relations and external predecessor relations
      relations = IssueRelation
        .select(:issue_from_id, :issue_to_id, :relation_type)
        .where(relation_type: DEPENDENCY_TYPES)
        .where(
          "issue_from_id IN (?) OR issue_to_id IN (?)",
          issue_ids_array, issue_ids_array
        )

      # Use a set to track added edges to avoid duplicates
      added_edges = Set.new
      external_predecessor_ids = Set.new

      relations.each do |relation|
        from_id = relation.issue_from_id
        to_id = relation.issue_to_id

        # Create unique edge key to avoid duplicates
        edge_key = [from_id, to_id]
        next if added_edges.include?(edge_key)

        # Case 1: Both in our issue set (internal relation)
        if @issue_ids.include?(from_id) && @issue_ids.include?(to_id)
          # For PRECEDES: from -> to (from must complete before to starts)
          # For BLOCKS: from -> to (from blocks to, so from must complete first)
          @graph[from_id] << to_id
          @reverse_graph[to_id] << from_id
          added_edges.add(edge_key)
        # Case 2: External predecessor (from is outside, to is inside)
        elsif !@issue_ids.include?(from_id) && @issue_ids.include?(to_id)
          external_predecessor_ids.add(from_id)
          @external_predecessors[to_id] ||= []
          @external_predecessors[to_id] << from_id
          added_edges.add(edge_key)
        end
        # Case 3: External successor (from is inside, to is outside) - ignored
      end

      # Load external predecessor Issues in bulk
      if external_predecessor_ids.any?
        external_issues = Issue.where(id: external_predecessor_ids.to_a).index_by(&:id)
        @external_predecessors.each do |issue_id, pred_ids|
          @external_predecessors[issue_id] = pred_ids.map { |id| external_issues[id] }.compact
        end
      end
    end
  end
end
